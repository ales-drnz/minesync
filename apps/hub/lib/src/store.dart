// Heart of the hub: spaces, generations, locks, push sessions, guards,
// retention and GC, settings. Everything durable goes through writeAtomic;
// the in-memory state is the truth while the hub runs and is rebuilt from
// /data at startup.
//
// Concurrency: a single isolate. Operations that move the head of a space
// run under its mutex; lock and heartbeat change the state synchronously
// and do not wait for the mutex (a long commit or GC does not block them).
// Everything that deletes generations or blobs (retention, manual cleanup,
// deleting a generation) runs under one single mutex.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';

import 'blobs.dart';
import 'clock.dart';
import 'disk.dart';
import 'events.dart';
import 'jsonfile.dart';
import 'members.dart';
import 'mutex.dart';
import 'settings.dart';
import 'state.dart';
import 'system.dart';
import 'zip.dart';

/// Parameters of the store's behaviour (tests shorten them).
final class StoreOptions {
  const StoreOptions({
    this.lockTtl = const Duration(seconds: 90),
    this.heartbeat = const Duration(seconds: 20),
    this.pushIdle = const Duration(hours: 1),
    this.committedKeep = const Duration(hours: 3),
    this.maxPushesPerMember = 4,
    this.maintenanceDelay = const Duration(seconds: 2),
    this.minFreeOverride,
    this.usageEvery = const Duration(minutes: 10),
    this.uploadIdle = const Duration(seconds: 60),
    this.blobMax = chunkMax,
  });

  final Duration lockTtl;
  final Duration heartbeat;

  /// Inactivity after which a push session expires.
  final Duration pushIdle;

  /// How long a committed push stays repeatable (idempotent commit).
  final Duration committedKeep;
  final int maxPushesPerMember;

  /// Wait between a commit and retention + GC (groups nearby commits).
  final Duration maintenanceDelay;

  /// Free-space threshold from MINESYNC_MIN_FREE: when set, it wins over
  /// «Admin › History and disk».
  final int? minFreeOverride;

  /// At most how often the disk usage per space is recomputed.
  final Duration usageEvery;

  /// Maximum silence in an upload body. A stalled client (laptop asleep,
  /// network dropped without FIN) would otherwise hold one of the
  /// [BlobStore.uploads] slots forever, and after a few cases nobody could
  /// save any more.
  final Duration uploadIdle;

  /// Largest blob a push may declare. Clients split every file of at least
  /// chunkThreshold bytes into chunks of at most chunkMax, so no real blob
  /// is larger; without a cap one push could declare a blob of any size,
  /// and the hub would accept (and drain) that many bytes for it.
  final int blobMax;
}

/// Outcome of a maintenance run (retention + GC).
final class MaintenanceReport {
  MaintenanceReport({this.error});
  int generationsDeleted = 0;
  int blobsDeleted = 0;
  int bytesFreed = 0;

  /// When set, the GC stopped without deleting anything.
  final String? error;

  GcReport toReport() =>
      GcReport(generations: generationsDeleted, blobs: blobsDeleted, bytes: bytesFreed);
}

/// What happened to a lock (for whoever records the play sessions).
enum LockChangeKind {
  /// Taken (also in place of a stale one: [LockChange.previous]).
  acquired,

  /// Heartbeat.
  renewed,

  /// Released by whoever held it.
  released,

  /// Taken away by force (forced release or takeover of a live lock):
  /// [LockChange.holder] is the lock that was removed.
  forced,

  /// Just went past the TTL without a heartbeat (once per silence).
  stale,
}

/// A change to the lock of a space. [holder] is the public view of the
/// lock concerned (without token or LAN address).
final class LockChange {
  const LockChange(this.space, this.kind, this.holder, {this.previous, this.lan});
  final String space;
  final LockChangeKind kind;
  final LockHolder holder;

  /// With [LockChangeKind.acquired]: the lock that was replaced, if any.
  final LockHolder? previous;

  /// LAN address declared by the host (for the DNS only, never to be
  /// exposed).
  final String? lan;
}

/// Plan of a cleanup: what stays and what would be deleted.
final class _GcPlan {
  /// Per space: generations on disk and those to delete.
  final rows = <SpaceState, ({List<int> ns, List<int> del})>{};

  /// Blobs used by something that stays (generations, open pushes, exports).
  final referenced = <String>{};

  /// Per space: blobs of the generations to delete, with their size.
  final doomed = <SpaceState, Map<String, int>>{};

  String? error;

  /// Bytes freed for [st] (blobs nothing else uses).
  int bytesOf(SpaceState st) {
    var n = 0;
    for (final e in (doomed[st] ?? const {}).entries) {
      if (!referenced.contains(e.key)) n += e.value;
    }
    return n;
  }

  /// Bytes freed overall (a blob counts once).
  int get bytes {
    final seen = <String>{};
    var n = 0;
    for (final d in doomed.values) {
      for (final e in d.entries) {
        if (!referenced.contains(e.key) && seen.add(e.key)) n += e.value;
      }
    }
    return n;
  }
}

/// Generations of a space to keep, given the numbers present.
typedef _KeepFn = Set<int> Function(SpaceState st, List<int> ns);

/// `Content-Encoding` values accepted for blob uploads, announced at push
/// begin. zstd blobs are stored as they arrive (see [BlobStore.putZstd]).
const blobEncodings = ['zstd', 'gzip'];

final class HubStore {
  HubStore({
    required this.root,
    required this.clock,
    required this.events,
    required this.blobs,
    required this.disk,
    this.options = const StoreOptions(),
    DnsRuntime? dns,
    HubExtras? extras,
    void Function(String)? log,
  }) : dns = dns ?? DnsRuntime(),
       extras = extras ?? HubExtras(),
       _log = log ?? ((m) => stderr.writeln(m));

  final String root;
  final Clock clock;
  final EventLog events;
  final BlobStore blobs;
  final DiskProbe disk;
  final StoreOptions options;

  /// State of the built-in DNS (for `dnsName`).
  final DnsRuntime dns;

  /// Data of /dl and of the web build.
  final HubExtras extras;
  final void Function(String) _log;

  Settings settings = Settings.defaults();

  /// Last change to the settings.
  SettingsChange? settingsChanged;

  /// World chip and last session in the space summaries (WorldExtras).
  WorldChip? Function(String id, String digest)? worldChipOf;

  /// True while the world summary of [digest] is still being computed.
  bool Function(String id, String digest)? worldPendingOf;
  SessionRecord? Function(String id)? lastSessionOf;
  final _settingsIo = Mutex();

  /// Called after every settings change (also at startup, by whoever
  /// registers), to apply them on the fly.
  final settingsListeners = <void Function(Settings)>[];

  /// Called synchronously on every lock change.
  final lockListeners = <void Function(LockChange)>[];

  /// Enrich the summary of a space (e.g. `world`, `lastSession`).
  final summaryDecorators = <SpaceSummary Function(SpaceSummary)>[];

  /// Enriches the view of a lock (e.g. `portCheck`) wherever it is
  /// returned.
  LockHolder Function(String space, LockHolder holder)? lockDecorator;

  final _spaces = <String, SpaceState>{};
  // deleted spaces (`space_gone`), also after a restart: gone.json
  final _gone = <String>{};
  final _goneIo = Mutex();
  final _pushes = <String, PushSession>{};
  final _expired = <String>{};
  final _rng = Random.secure();

  // GC: while it runs, every operation that refers to blobs "pins" them
  // here synchronously; the GC does not delete a pinned blob.
  bool _gcRunning = false;
  final _pinned = <String>{};

  // blobs of a commit or restore in progress, from the blob check until the
  // new head is in memory: they also hold for a GC that started halfway and
  // does not see the new generation yet (counted per hash)
  final _held = <String, int>{};

  // a commit never leaves orphan blobs: only abandoned or expired pushes,
  // deleted generations, deleted spaces and a restart (half-done uploads)
  // do. As long as none of this happens, the maintenance after a save does
  // not reread all the generations
  bool _sweepNeeded = true;

  // blobs being read by a ZIP export: no GC touches them
  final _leases = <Set<String>>[];
  final _maint = Mutex();
  Timer? _maintTimer;
  Future<MaintenanceReport>? _maintRunning;
  Timer? _sweepTimer;
  Timer? _staleTimer;
  int _lastDiskFull = -1 << 62;
  int _lastDiskWarn = -1 << 62;
  int _lastGcError = -1 << 62;

  HubUsage? _usage;
  Future<HubUsage>? _usageRunning;
  int _usageAt = -1 << 62;

  String get spacesDir => '$root/spaces';
  String get pushesDir => '$root/pushes';
  String get settingsPath => '$root/settings.json';
  String get gonePath => '$root/gone.json';

  // ---------------------------------------------------------------- opening

  Future<void> open() async {
    await Directory(spacesDir).create(recursive: true);
    await Directory(pushesDir).create(recursive: true);
    await sweepPartFiles(root);
    await sweepPartFiles(pushesDir);
    final s = await tryReadJsonFile(settingsPath);
    if (s is Map<String, Object?>) {
      settings = Settings.fromJson(s['sections'] ?? s);
      try {
        if (s['changed'] != null) settingsChanged = SettingsChange.fromJson(s['changed']);
      } on FormatException {
        // informational only
      }
    }
    final gone = await tryReadJsonFile(gonePath);
    if (gone is List<Object?>) _gone.addAll(gone.whereType<String>());
    final known = _gone.length;
    await for (final e in Directory(spacesDir).list()) {
      if (e is! Directory) continue;
      final name = e.uri.pathSegments.where((p) => p.isNotEmpty).last;
      if (name.startsWith('.deleted-')) {
        // interrupted deletion: it is completed (.deleted-<id>-<random>)
        final cut = name.lastIndexOf('-');
        if (cut > '.deleted-'.length) _gone.add(name.substring('.deleted-'.length, cut));
        await e.delete(recursive: true);
        continue;
      }
      final st = await _loadSpace(e.path);
      if (st != null) _spaces[st.id] = st;
    }
    if (_gone.length != known) await _saveGone();
    await _loadPushes();
    _sweepTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      expirePushes();
      diskTick();
    });
    _staleTimer = Timer.periodic(const Duration(seconds: 5), (_) => checkStaleLocks());
  }

  Future<SpaceState?> _loadSpace(String dir) async {
    final SpaceMeta meta;
    try {
      meta = SpaceMeta.fromJson(await readJsonFile('$dir/space.json'));
    } catch (e) {
      // folder without a valid descriptor: not a space
      _log('hub: skipping $dir: $e');
      return null;
    }
    final st = SpaceState(meta, dir);
    await Directory(st.generationsDir).create(recursive: true);
    await sweepPartFiles(dir);
    await sweepPartFiles(st.generationsDir);
    await _loadHead(st);
    final lock = await tryReadJsonFile('$dir/lock.json');
    if (lock != null) {
      try {
        st.lock = LockState.fromJson(lock, clock, options.lockTtl);
      } on FormatException catch (e) {
        _log('hub: ${meta.id}: lock.json unreadable ($e), ignored');
      }
    }
    return st;
  }

  /// Numbers of the generations present on disk, in order.
  Future<List<int>> _genNumbers(SpaceState st) async {
    final out = <int>[];
    try {
      await for (final f in Directory(st.generationsDir).list()) {
        final name = f.uri.pathSegments.last;
        if (f is! File || !name.endsWith('.json')) continue;
        final n = int.tryParse(name.substring(0, name.length - 5));
        if (n != null && n > 0 && '$n.json' == name) out.add(n);
      }
    } on FileSystemException {
      if (!st.deleted) rethrow;
    }
    out.sort();
    return out;
  }

  /// Reads and verifies generation [n]: consistent number and a digest equal
  /// to the manifest's. Throws [FormatException] or [FileSystemException].
  Future<StoredGeneration> _readGen(SpaceState st, int n) async {
    final j = await readJsonFile(st.genPath(n));
    final gen = Generation.fromJson(j);
    if (gen.n != n) throw FormatException('generation $n: the file says ${gen.n}');
    if (gen.manifest.digest() != gen.digest) {
      throw FormatException('generation $n: digest differs from the manifest');
    }
    final pid = (j! as Map<String, Object?>)['pushId'];
    return (gen: gen, pushId: pid is String ? pid : null);
  }

  /// Only the summary of generation [n], without verifying the manifest.
  Future<GenerationSummary> _readSummary(SpaceState st, int n) async {
    final s = GenerationSummary.fromJson(await readJsonFile(st.genPath(n)));
    if (s.n != n) throw FormatException('generation $n: the file says ${s.n}');
    return s;
  }

  /// Head from head.json; if unreadable or inconsistent it is rebuilt from
  /// the highest valid generation. Generations beyond the head (commit
  /// interrupted before moving it, or unreadable files) are set aside as
  /// `<n>.json.orphan`.
  Future<void> _loadHead(SpaceState st) async {
    final ns = await _genNumbers(st);
    int? n;
    String? digest;
    final h = await tryReadJsonFile('${st.dir}/head.json');
    if (h is Map<String, Object?> && h['n'] is int && h['digest'] is String) {
      n = h['n']! as int;
      digest = h['digest']! as String;
    }
    StoredGeneration? head;
    var valid = false;
    if (n == 0 && digest == emptyDigest) {
      valid = true;
    } else if (n != null && n > 0) {
      try {
        head = await _readGen(st, n);
        valid = head.gen.digest == digest;
      } catch (_) {
        valid = false;
      }
    }
    if (!valid) {
      head = null;
      for (final k in ns.reversed) {
        try {
          head = await _readGen(st, k);
          break;
        } catch (e) {
          _log('hub: ${st.id}: generation $k unreadable ($e)');
        }
      }
      n = head?.gen.n ?? 0;
      _log('hub: ${st.id}: head.json invalid, head rebuilt from generation $n');
    }
    final headN = n!;
    for (final k in ns.where((k) => k > headN)) {
      await File(st.genPath(k)).rename('${st.genPath(k)}.orphan');
    }
    if (head != null) {
      st
        ..headN = head.gen.n
        ..headDigest = head.gen.digest
        ..headManifest = head.gen.manifest
        ..headSummary = head.gen.summary
        ..headPushId = head.pushId;
    }
    if (!valid) await _writeHead(st);
    // summaries for the history (unreadable files stay out: the GC notices
    // and stops). For the generations below the head only the summary is
    // read: manifest and digest are verified when needed (read, restore,
    // GC), so startup does not depend on the history kept.
    for (final k in ns.where((k) => k <= headN)) {
      if (k == headN && head != null) {
        st.summaries[k] = head.gen.summary;
        continue;
      }
      try {
        st.summaries[k] = await _readSummary(st, k);
      } catch (e) {
        _log('hub: ${st.id}: generation $k unreadable ($e)');
      }
    }
  }

  Future<void> _writeHead(SpaceState st) =>
      writeJsonAtomic('${st.dir}/head.json', {'n': st.headN, 'digest': st.headDigest});

  Future<void> _loadPushes() async {
    await for (final f in Directory(pushesDir).list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        final p = PushSession.fromJson(await readJsonFile(f.path), clock);
        if (!_spaces.containsKey(p.space)) {
          await f.delete();
          continue;
        }
        _pushes[p.id] = p;
      } catch (e) {
        _log('hub: push session unreadable ${f.path}: $e');
        await f.delete();
      }
    }
  }

  Future<void> close() async {
    _sweepTimer?.cancel();
    _staleTimer?.cancel();
    _maintTimer?.cancel();
    await _maintRunning;
    await _usageRunning?.catchError((Object _) => _emptyUsage());
    await _maint.run(() {});
  }

  // ---------------------------------------------------------------- utilities

  String _randomId(int bytes) {
    final sb = StringBuffer();
    for (var i = 0; i < bytes; i++) {
      sb.write(_rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  SpaceState _space(String id) {
    final st = _spaces[id];
    if (st != null && !st.deleted) return st;
    if (_gone.contains(id)) throw ApiError(ErrorCode.spaceGone, 'space $id was deleted');
    throw ApiError(ErrorCode.notFound, 'space $id: not found');
  }

  void _pin(Iterable<String> hashes) {
    if (_gcRunning) _pinned.addAll(hashes);
  }

  bool _leased(String h) => _leases.any((s) => s.contains(h));

  /// Keeps [hashes] safe from any GC until the returned function is called;
  /// if a GC is running at that moment they stay pinned until it ends (the
  /// next one will see the new head).
  void Function() _hold(Iterable<String> hashes) {
    final hs = hashes.toList(growable: false);
    for (final h in hs) {
      _held[h] = (_held[h] ?? 0) + 1;
    }
    return () {
      for (final h in hs) {
        final c = _held[h]! - 1;
        if (c == 0) {
          _held.remove(h);
        } else {
          _held[h] = c;
        }
      }
      if (_gcRunning) _pinned.addAll(hs);
    };
  }

  /// Protects [hashes] from any GC until the returned function is called
  /// (ZIP export in progress).
  void Function() leaseBlobs(Set<String> hashes) {
    _leases.add(hashes);
    var done = false;
    return () {
      if (done) return;
      done = true;
      _leases.remove(hashes);
    };
  }

  Settings effectiveSettings(SpaceState st) => settings.withOverrides(st.meta.overrides);

  /// Effective settings of space [id]; the global ones if it does not exist.
  Settings effectiveSettingsOf(String id) {
    final st = _spaces[id];
    return st == null ? settings : effectiveSettings(st);
  }

  /// Generation [n] of the space, from memory if it is the head.
  Future<StoredGeneration> _gen(SpaceState st, int n) async {
    if (n == st.headN && st.headSummary != null) {
      return (gen: Generation(st.headSummary!, st.headManifest), pushId: st.headPushId);
    }
    try {
      return await _readGen(st, n);
    } on FormatException catch (e) {
      // file damaged on the hub, not a wrong request
      throw ApiError(ErrorCode.internal, 'generation $n unreadable (${e.message})');
    }
  }

  ApiError _genNotFound(int n) =>
      ApiError(ErrorCode.notFound, 'generation $n: not found', details: {'generation': n});

  LockHolder _holder(SpaceState st, LockState l) {
    final h = l.holder(clock, options.lockTtl);
    final d = lockDecorator;
    return d == null ? h : d(st.id, h);
  }

  void _lockChanged(LockChange c) {
    for (final f in lockListeners.toList()) {
      try {
        f(c);
      } catch (e, s) {
        _log('hub: lock listener: $e\n$s');
      }
    }
  }

  // ---------------------------------------------------------------- disk

  DiskInfo diskInfo() {
    final u = disk(root);
    if (u == null) return const DiskInfo(free: -1, total: -1, minFree: 0);
    return DiskInfo(free: u.free, total: u.total, minFree: minFreeFor(u.total));
  }

  /// Effective threshold: MINESYNC_MIN_FREE if set, otherwise «Admin › History and disk».
  int minFreeFor(int total) => options.minFreeOverride ?? settings.disk.thresholdFor(total);

  /// Throws `disk_full` if the free space is below the threshold. At most one
  /// `disk` `full` event per hour; below twice the threshold, one `warn` at
  /// most every 6 hours.
  void checkDisk() {
    final u = disk(root);
    if (u == null) return;
    final min = minFreeFor(u.total);
    if (u.free >= min) {
      _warnDisk(u, min);
      return;
    }
    final now = clock.monoMs();
    if (now - _lastDiskFull >= const Duration(hours: 1).inMilliseconds) {
      _lastDiskFull = now;
      events.publish(
        EventType.disk,
        data: {'free': u.free, 'total': u.total, 'minFree': min, 'level': 'full'},
      );
    }
    throw ApiError(
      ErrorCode.diskFull,
      'hub storage is full: ${u.free} bytes free, at least $min required',
      details: {'free': u.free, 'minFree': min},
    );
  }

  void _warnDisk(DiskUsage u, int min) {
    if (u.free >= 2 * min) return;
    final now = clock.monoMs();
    if (now - _lastDiskWarn < const Duration(hours: 6).inMilliseconds) return;
    _lastDiskWarn = now;
    events.publish(
      EventType.disk,
      data: {'free': u.free, 'total': u.total, 'minFree': min, 'level': 'warn'},
    );
  }

  /// Periodic space check (only the warning, no refusals).
  void diskTick() {
    final u = disk(root);
    if (u == null) return;
    final min = minFreeFor(u.total);
    if (u.free >= min) _warnDisk(u, min);
  }

  // ---------------------------------------------------------------- settings

  /// `GET /settings`.
  HubSettings hubSettings() => HubSettings(
    sections: settings.sections,
    defaults: const SettingsSections(),
    changed: settingsChanged,
  );

  Future<void> _saveSettings(Settings s, SettingsChange? c) => writeJsonAtomic(settingsPath, {
    'sections': s.toJson(),
    if (c != null) 'changed': c.toJson(),
  }, mode: 0x180);

  void _notifySettings() {
    for (final f in settingsListeners.toList()) {
      try {
        f(settings);
      } catch (e, s) {
        _log('hub: applying the settings: $e\n$s');
      }
    }
  }

  /// `PATCH /settings/{section}`: validates everything, saves, applies and
  /// publishes.
  Future<HubSettings> patchSettings(Identity who, String section, Object? body) => _settingsIo.run(
    () async {
      if (!isSettingsSection(section)) {
        throw ApiError(ErrorCode.notFound, 'no such settings section: $section');
      }
      final values = validateSection(section, body);
      final next = settings.withValues(section, values);
      final c = _change(who, section);
      await _saveSettings(next, c);
      settings = next;
      settingsChanged = c;
      events.publish(EventType.settings, actor: who.name, data: settingsEventData(section, values));
      _notifySettings();
      return hubSettings();
    },
  );

  SettingsChange _change(Identity who, String section) =>
      SettingsChange(by: who.name, byId: who.id, at: clock.wallMs(), section: section);

  /// Records a change made elsewhere (Telegram) as «Last change: …».
  /// Publishes no events: whoever made the change does.
  Future<void> noteSettingsChange(Identity who, String section) => _settingsIo.run(() async {
    final c = _change(who, section);
    await _saveSettings(settings, c);
    settingsChanged = c;
  });

  // ---------------------------------------------------------------- spaces

  SpaceSummary _summary(SpaceState st) {
    var s = SpaceSummary(
      id: st.id,
      name: st.meta.name,
      profile: st.meta.profile,
      createdAt: st.meta.createdAt,
      head: st.headSummary,
      lock: st.lock == null ? null : _holder(st, st.lock!),
      dnsName: dns.nameOf(st.id),
      world: worldChipOf?.call(st.id, st.headDigest),
      worldPending: worldPendingOf?.call(st.id, st.headDigest) ?? false,
      lastSession: lastSessionOf?.call(st.id),
    );
    for (final d in summaryDecorators.toList()) {
      try {
        s = d(s);
      } catch (e, stack) {
        _log('hub: ${st.id}: summary: $e\n$stack');
      }
    }
    return s;
  }

  SpaceDetails _details(SpaceState st) {
    final prof = settings.exclusionsOf(st.meta.profile);
    return SpaceDetails(
      _summary(st),
      exclusions: [...prof, ...st.meta.exclusions],
      ownExclusions: st.meta.exclusions,
      profileExclusions: prof,
      settings: effectiveSettings(st).spaceSettings,
      inherited: settings.spaceSettings,
      overrides: st.meta.overrides,
      usage: _usage?.spaces[st.id],
    );
  }

  List<SpaceSummary> listSpaces() {
    final out = [for (final s in _spaces.values) _summary(s)];
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  Map<String, Object?> details(String id) => _details(_space(id)).toJson();

  /// Summary of a space (for whoever adds endpoints).
  SpaceSummary summary(String id) => _summary(_space(id));

  /// Ids of the spaces present.
  Iterable<String> get spaceIds => _spaces.keys;

  /// Id of a space from its name: lowercase, digits and dashes; unique.
  String slugFor(String name) {
    var s = name.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-');
    s = s.replaceAll(RegExp(r'^-+|-+$'), '');
    if (s.length > 48) s = s.substring(0, 48).replaceAll(RegExp(r'-+$'), '');
    if (s.isEmpty) s = 'space';
    // a Windows device name (con, aux, ...) is not a valid folder
    if (checkPath(s) != null) s = 'space-$s';
    var id = s;
    for (var i = 2; _spaces.containsKey(id) || _gone.contains(id); i++) {
      id = '$s-$i';
    }
    return id;
  }

  Future<Map<String, Object?>> createSpace(
    Identity who, {
    required String name,
    required Profile profile,
    List<String> exclusions = const [],
  }) async {
    final n = validateSpaceName(name);
    final ex = validateExclusions(exclusions);
    final id = slugFor(n);
    final dir = '$spacesDir/$id';
    final meta = SpaceMeta(
      id: id,
      name: n,
      profile: profile,
      createdAt: clock.wallMs(),
      exclusions: ex,
    );
    final st = SpaceState(meta, dir);
    _spaces[id] = st; // reserves the id right away
    final existed = await Directory(dir).exists();
    try {
      await Directory(st.generationsDir).create(recursive: true);
      await writeJsonAtomic('$dir/space.json', meta.toJson());
      await _writeHead(st);
      await fsyncDir(spacesDir);
    } catch (_) {
      _spaces.remove(id);
      // without space.json the folder does not become a space on restart; a
      // folder that was already there (not loaded) is left as it is
      try {
        if (existed) {
          await File('$dir/space.json').delete();
        } else {
          await Directory(dir).delete(recursive: true);
        }
      } on FileSystemException catch (e) {
        _log('hub: $id: creation cancelled, cleanup failed: $e');
      }
      rethrow;
    }
    events.publish(EventType.spaceCreate, space: id, actor: who.name, data: {'name': n});
    return _details(st).toJson();
  }

  /// Name, own exclusions and overrides of a space. The overrides also
  /// update «Last change: …» (section `spaces`).
  Future<Map<String, Object?>> patchSpace(Identity who, String id, Map<String, Object?> body) {
    final st = _space(id);
    return st.mutex.run(() async {
      _space(id);
      String? name;
      List<String>? ex;
      Map<String, Object?>? ov;
      for (final k in body.keys) {
        if (k != 'name' && k != 'exclusions' && k != 'overrides') {
          throw ApiError(ErrorCode.badRequest, 'unknown field $k', details: {'field': k});
        }
      }
      if (body.containsKey('name')) {
        final v = body['name'];
        if (v is! String) {
          throw const ApiError(
            ErrorCode.badRequest,
            'name: expected a string',
            details: {'field': 'name'},
          );
        }
        name = validateSpaceName(v);
      }
      if (body.containsKey('exclusions')) {
        final v = body['exclusions'];
        if (v is! List<Object?> || v.any((e) => e is! String)) {
          throw const ApiError(
            ErrorCode.badRequest,
            'exclusions: expected a list of strings',
            details: {'field': 'exclusions'},
          );
        }
        ex = validateExclusions(v.cast<String>());
      }
      if (body.containsKey('overrides')) ov = mergeOverrides(st.meta.overrides, body['overrides']);
      final meta = st.meta.copyWith(name: name, exclusions: ex, overrides: ov);
      await writeJsonAtomic('${st.dir}/space.json', meta.toJson());
      st.meta = meta;
      events.publish(
        EventType.spaceUpdate,
        space: id,
        actor: who.name,
        data: {'fields': body.keys.toList()},
      );
      if (ov != null) {
        await _settingsIo.run(() async {
          final c = _change(who, 'spaces');
          await _saveSettings(settings, c);
          settingsChanged = c;
        });
      }
      return _details(st).toJson();
    });
  }

  Future<void> deleteSpace(Identity who, String id) {
    final st = _space(id);
    return st.mutex.run(() async {
      _space(id);
      final l = st.lock;
      if (l != null && !l.isStale(clock, options.lockTtl)) throw _lockedBy(st, l);
      _sweepNeeded = true;
      final trash = '$spacesDir/.deleted-$id-${_randomId(4)}';
      await Directory(st.dir).rename(trash);
      // Point of no return: the space is gone from disk, and a restart
      // finishes deleting any .deleted-* folder. Memory follows at once,
      // and the cleanup below is best effort: an error there must not
      // answer 500 for a deletion that happened, nor skip the event.
      st
        ..deleted = true
        ..lock = null;
      _spaces.remove(id);
      _gone.add(id);
      try {
        await fsyncDir(spacesDir);
      } catch (e) {
        _log('hub: deleting space $id: fsync of spaces/ failed: $e');
      }
      await _saveGone();
      for (final p in _pushes.values.where((p) => p.space == id).toList()) {
        await _dropPush(p, expired: false);
      }
      try {
        await Directory(trash).delete(recursive: true);
      } catch (e) {
        _log('hub: deleting space $id: $trash left behind, removed at the next start: $e');
      }
      events.publish(EventType.spaceDelete, space: id, actor: who.name);
      scheduleMaintenance();
    });
  }

  /// Writes the ids of the deleted spaces. An error does not undo the
  /// deletion: after a restart the space would answer `not_found`.
  Future<void> _saveGone() => _goneIo.run(() async {
    try {
      await writeJsonAtomic(gonePath, _gone.toList()..sort());
    } catch (e) {
      _log('hub: gone.json not written: $e');
    }
  });

  /// `POST /exclusions/test`: [path] against the exclusions of a space, of a
  /// profile or of an unsaved list ([patterns]).
  ExclusionTest testExclusions({
    required String path,
    String? spaceId,
    Profile? profile,
    List<String>? patterns,
  }) {
    if (utf8.encode(path).length > maxPathBytes) {
      throw const ApiError(
        ErrorCode.badRequest,
        'path: at most 1024 bytes',
        details: {'field': 'path'},
      );
    }
    List<String> prof = const [];
    List<String> own = const [];
    if (patterns != null) {
      own = patterns;
    } else if (spaceId != null) {
      final st = _space(spaceId);
      prof = settings.exclusionsOf(st.meta.profile);
      own = st.meta.exclusions;
    } else {
      prof = settings.exclusionsOf(profile ?? Profile.minecraft);
    }
    final hit = Exclusions([...prof, ...own]).firstMatch(path);
    if (hit == null) return ExclusionTest(path: path, excluded: false);
    final ExclusionSource src;
    if (systemExclusions.contains(hit)) {
      src = ExclusionSource.system;
    } else if (patterns != null) {
      src = ExclusionSource.draft;
    } else if (prof.any((p) => p.trim() == hit)) {
      src = ExclusionSource.profile;
    } else {
      src = ExclusionSource.space;
    }
    return ExclusionTest(path: path, excluded: true, pattern: hit, source: src);
  }

  // ---------------------------------------------------------------- generations

  GenerationSummary _genZero(SpaceState st) => GenerationSummary(
    n: 0,
    parent: 0,
    digest: emptyDigest,
    authorId: '',
    author: '',
    message: '',
    ts: st.meta.createdAt,
    kind: GenerationKind.push,
    stats: const GenerationStats(files: 0, size: 0),
  );

  /// History, most recent first: generations with n < [before].
  Map<String, Object?> history(String id, {int? before, int limit = 50}) {
    final st = _space(id);
    final out = <GenerationSummary>[];
    for (final n in st.summaries.keys.toList().reversed) {
      if (before != null && n >= before) continue;
      out.add(st.summaries[n]!);
      if (out.length >= limit) break;
    }
    final more = out.isNotEmpty && st.summaries.firstKey()! < out.last.n;
    return {
      'generations': [for (final g in out) g.toJson()],
      'next': more ? out.last.n : null,
    };
  }

  /// A complete generation; null [n] = the head.
  Future<Generation> generation(String id, int? n) async {
    final st = _space(id);
    final k = n ?? st.headN;
    if (k == 0) return Generation(_genZero(st), Manifest.empty);
    if (!st.summaries.containsKey(k)) throw _genNotFound(k);
    try {
      return (await _gen(st, k)).gen;
    } on FileSystemException {
      throw _genNotFound(k);
    }
  }

  GenerationStats _stats(Manifest parent, Manifest m) {
    final d = ManifestDiff(parent, m);
    return GenerationStats(
      files: m.length,
      size: m.totalSize,
      added: d.added.length,
      changed: d.changed.length,
      removed: d.removed.length,
    );
  }

  /// Writes the generation and then moves the head. Must be called under the
  /// mutex.
  Future<GenerationSummary> _commitGeneration(
    SpaceState st, {
    required Identity who,
    required Manifest manifest,
    required String message,
    required GenerationKind kind,
    int? restoredFrom,
    String? restoredPath,
    List<DamagedFile> damaged = const [],
    String? pushId,
  }) async {
    final n = st.headN + 1;
    final summary = GenerationSummary(
      n: n,
      parent: st.headN,
      digest: manifest.digest(),
      authorId: who.id,
      author: who.name,
      message: message,
      ts: clock.wallMs(),
      kind: kind,
      stats: _stats(st.headManifest, manifest),
      restoredFrom: restoredFrom,
      restoredPath: restoredPath,
      damaged: damaged,
    );
    final gen = Generation(summary, manifest);
    await writeJsonAtomic(st.genPath(n), {...gen.toJson(), 'pushId': ?pushId});
    await writeJsonAtomic('${st.dir}/head.json', {'n': n, 'digest': summary.digest});
    st
      ..headN = n
      ..headDigest = summary.digest
      ..headManifest = manifest
      ..headSummary = summary
      ..headPushId = pushId;
    st.summaries[n] = summary;
    return summary;
  }

  List<String> _missingBlobs(Manifest m) => [
    for (final b in m.blobs)
      if (!blobs.has(b)) b,
  ];

  Future<GenerationSummary> restore(Identity who, String id, int n, {String message = ''}) {
    final st = _space(id);
    return st.mutex.run(() async {
      _space(id);
      // B-GEN-14: with a live lock, even the same admin's, a session may be
      // in progress on the current head and its push would end up in
      // stale_base
      final l = st.lock;
      if (l != null && !l.isStale(clock, options.lockTtl)) throw _lockedBy(st, l);
      checkDisk();
      if (n < 0 || n > st.headN || (n > 0 && !st.summaries.containsKey(n))) {
        throw _genNotFound(n);
      }
      final Manifest m;
      try {
        m = n == 0 ? Manifest.empty : (await _gen(st, n)).gen.manifest;
      } on FileSystemException {
        throw _genNotFound(n);
      }
      final release = _hold(m.blobs);
      final GenerationSummary s;
      try {
        final missing = _missingBlobs(m);
        if (missing.isNotEmpty) {
          throw ApiError(
            ErrorCode.blobsMissing,
            'generation $n: ${missing.length} blobs are missing',
            details: {'missing': missing.take(1000).toList()},
          );
        }
        s = await _commitGeneration(
          st,
          who: who,
          manifest: m,
          message: message.isEmpty ? 'restore of generation $n' : message,
          kind: GenerationKind.restore,
          restoredFrom: n,
        );
      } finally {
        release();
      }
      events.publish(
        EventType.restore,
        space: id,
        actor: who.name,
        data: {'n': s.n, 'restoredFrom': n},
      );
      scheduleMaintenance();
      return s;
    });
  }

  /// The most recent generation before [below] in which [path] exists and is
  /// not marked damaged, with its entry; null if none. Unreadable
  /// generations are skipped.
  Future<(int, FileEntry)?> _lastIntact(SpaceState st, String path, int below) async {
    for (final k in st.summaries.keys.toList().reversed) {
      if (k >= below) continue;
      final s = st.summaries[k]!;
      if (s.damaged.any((d) => d.path == path)) continue;
      try {
        final e = (await _gen(st, k)).gen.manifest[path];
        if (e != null) return (k, e);
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  /// Restores a single file (B-GEN-12, B-GEN-14): a new generation equal to
  /// the head with [req.path] taken from [req.from] (0 = the most recent
  /// intact one before the head). Refused with any live lock.
  Future<GenerationSummary> restoreFile(Identity who, String id, RestoreFileRequest req) {
    final st = _space(id);
    final problem = checkPath(req.path);
    if (problem != null) {
      throw ApiError(
        ErrorCode.badPath,
        'invalid path "${req.path}" (${problem.name})',
        details: {'path': req.path, 'reason': problem.name},
      );
    }
    if (req.from < 0) {
      throw const ApiError(ErrorCode.badRequest, 'from: invalid', details: {'field': 'from'});
    }
    return st.mutex.run(() async {
      _space(id);
      final l = st.lock;
      if (l != null && !l.isStale(clock, options.lockTtl)) throw _lockedBy(st, l);
      checkDisk();
      final int from;
      final FileEntry entry;
      if (req.from == 0) {
        final hit = await _lastIntact(st, req.path, st.headN);
        if (hit == null) {
          throw ApiError(
            ErrorCode.notFound,
            '${req.path}: no earlier intact version',
            details: {'path': req.path},
          );
        }
        (from, entry) = hit;
      } else {
        if (req.from > st.headN || !st.summaries.containsKey(req.from)) {
          throw _genNotFound(req.from);
        }
        final Manifest m;
        try {
          m = (await _gen(st, req.from)).gen.manifest;
        } on FileSystemException {
          throw _genNotFound(req.from);
        }
        final e = m[req.path];
        if (e == null) {
          throw ApiError(
            ErrorCode.notFound,
            '${req.path}: not in generation ${req.from}',
            details: {'path': req.path, 'generation': req.from},
          );
        }
        from = req.from;
        entry = e;
      }
      final release = _hold(entry.blobs);
      final GenerationSummary s;
      try {
        final missing = [
          for (final b in entry.blobs)
            if (!blobs.has(b)) b,
        ];
        if (missing.isNotEmpty) {
          throw ApiError(
            ErrorCode.blobsMissing,
            '${req.path}: ${missing.length} blobs are missing',
            details: {'missing': missing},
          );
        }
        final files = Map.of(st.headManifest.files)..[req.path] = entry;
        final m = Manifest(files);
        s = await _commitGeneration(
          st,
          who: who,
          manifest: m,
          message: req.message.isEmpty
              ? 'restore of ${req.path} from generation $from'
              : req.message,
          kind: GenerationKind.restore,
          restoredFrom: from,
          restoredPath: req.path,
          damaged: [
            for (final d in st.headSummary?.damaged ?? const <DamagedFile>[])
              if (d.path != req.path) d,
          ],
        );
      } finally {
        release();
      }
      events.publish(
        EventType.restoreFile,
        space: id,
        actor: who.name,
        data: {'n': s.n, 'restoredFrom': from, 'path': req.path},
      );
      scheduleMaintenance();
      return s;
    });
  }

  /// Differences of generation [n] with the previous one kept.
  Future<GenerationChanges> diff(String id, int n, {int limit = diffDefaultLimit}) async {
    final st = _space(id);
    if (n == 0) {
      return const GenerationChanges(
        n: 0,
        parent: 0,
        added: DiffSection.empty,
        changed: DiffSection.empty,
        removed: DiffSection.empty,
      );
    }
    final s = st.summaries[n];
    if (s == null) throw _genNotFound(n);
    final Generation g;
    try {
      g = (await _gen(st, n)).gen;
    } on FileSystemException {
      throw _genNotFound(n);
    }
    var parent = s.parent;
    if (parent != 0 && !st.summaries.containsKey(parent)) {
      parent = st.summaries.lastKeyBefore(n) ?? 0;
    }
    var pm = Manifest.empty;
    if (parent != 0) {
      try {
        pm = (await _gen(st, parent)).gen.manifest;
      } catch (e) {
        throw ApiError(ErrorCode.internal, 'generation $parent unreadable ($e)');
      }
    }
    final d = ManifestDiff(pm, g.manifest);
    DiffSection section(List<String> paths, DiffEntry Function(String) f) {
      final sorted = [...paths]..sort();
      return DiffSection(total: sorted.length, items: [for (final p in sorted.take(limit)) f(p)]);
    }

    final damaged = <DamagedReport>[];
    for (final f in s.damaged) {
      final hit = await _lastIntact(st, f.path, n);
      damaged.add(DamagedReport(file: f, lastIntact: hit?.$1));
    }
    return GenerationChanges(
      n: n,
      parent: parent,
      added: section(d.added, (p) => DiffEntry(path: p, size: g.manifest[p]!.size)),
      changed: section(
        d.changed,
        (p) => DiffEntry(path: p, size: g.manifest[p]!.size, prevSize: pm[p]!.size),
      ),
      removed: section(d.removed, (p) => DiffEntry(path: p, size: pm[p]!.size)),
      damaged: damaged,
    );
  }

  /// Prepares the ZIP export of generation [n] (null = the head): checks
  /// that all the blobs are there (`blobs_missing` otherwise, B-SPACE-03)
  /// and protects them from the GC until `release` is called.
  Future<({ZipPlan plan, String fileName, void Function() release})> exportZip(
    String id,
    int? n, {
    bool force64 = false,
  }) async {
    final st = _space(id);
    final g = await generation(id, n);
    final m = g.manifest;
    final release = leaseBlobs(m.blobs);
    try {
      final missing = _missingBlobs(m);
      if (missing.isNotEmpty) {
        throw ApiError(
          ErrorCode.blobsMissing,
          'generation ${g.n}: ${missing.length} blobs are missing',
          details: {'missing': missing.take(1000).toList()},
        );
      }
      final paths = m.files.keys.toList()..sort();
      final items = [
        for (final p in paths)
          ZipItem(name: p, size: m[p]!.size, blobs: m[p]!.blobs.toList(), exec: m[p]!.x),
      ];
      final plan = ZipPlan(
        items,
        time: DateTime.fromMillisecondsSinceEpoch(g.summary.ts),
        force64: force64,
      );
      return (plan: plan, fileName: '${st.id}-${g.n}.zip', release: release);
    } catch (_) {
      release();
      rethrow;
    }
  }

  // ---------------------------------------------------------------- lock

  ApiError _lockedBy(SpaceState st, LockState l) => ApiError(
    ErrorCode.locked,
    'space ${st.id} is locked by ${l.name}',
    details: {'lock': _holder(st, l).toJson()},
  );

  Future<void> _persistLock(SpaceState st) => st.lockIo.run(() async {
    if (st.deleted) return;
    final l = st.lock;
    final path = '${st.dir}/lock.json';
    if (l != null) {
      await writeJsonAtomic(path, l.toJson(), mode: 0x180);
    } else {
      try {
        await File(path).delete();
        await fsyncDir(st.dir);
      } on FileSystemException {
        // already gone
      }
    }
  });

  int _duration(LockState l) => max(0, clock.wallMs() - l.since);

  /// Takes the lock. Throws `locked` if another holds it alive (or the same
  /// member without force), `forbidden` if forcing another's live lock
  /// without being an admin, `disk_full` when the disk is full.
  ///
  /// Runs under the space mutex: a commit or restore that has already
  /// checked the lock finishes moving the head before another takes it, so
  /// whoever takes it always starts from the right head. With [expect]
  /// (forcing) it takes the lock only if it is still the one indicated.
  Future<(LockGrant, LockHolder)> acquire(
    Identity who, {
    required bool admin,
    required String id,
    required LockInfo info,
    bool force = false,
    LockExpect? expect,
    String? ip,
  }) {
    final st = _space(id);
    return st.mutex.run(() async {
      _space(id);
      return _acquire(st, who, admin: admin, info: info, force: force, expect: expect, ip: ip);
    });
  }

  Future<(LockGrant, LockHolder)> _acquire(
    SpaceState st,
    Identity who, {
    required bool admin,
    required LockInfo info,
    required bool force,
    required LockExpect? expect,
    required String? ip,
  }) async {
    final id = st.id;
    checkDisk();
    final prev = st.lock;
    if (force && expect != null && prev != null && !expect.matches(prev)) {
      throw _lockedBy(st, prev);
    }
    final live = prev != null && !prev.isStale(clock, options.lockTtl);
    if (live) {
      if (!force) throw _lockedBy(st, prev);
      if (prev.memberId != who.id && !admin) {
        throw const ApiError(ErrorCode.forbidden, 'only an admin can take over a live lock');
      }
    }
    final l = LockState(
      token: _randomId(32),
      memberId: who.id,
      name: who.name,
      since: clock.wallMs(),
      lastBeat: clock.wallMs(),
      lastBeatMono: clock.monoMs(),
      info: info,
      ip: ip,
    );
    final prevHolder = prev == null ? null : _holder(st, prev);
    st.lock = l;
    try {
      await _persistLock(st);
    } catch (_) {
      // the client does not receive the token: the lock must not stay in memory
      if (identical(st.lock, l)) st.lock = prev;
      rethrow;
    }
    if (live) {
      events.publish(
        EventType.force,
        space: id,
        actor: who.name,
        data: {'from': prev.name, if (prev.isPlay) 'durationMs': _duration(prev)},
      );
      _lockChanged(LockChange(id, LockChangeKind.forced, prevHolder!));
    } else {
      events.publish(
        EventType.lock,
        space: id,
        actor: who.name,
        data: {if (info.action != null) 'action': info.action, 'tookOver': ?prev?.name},
      );
    }
    final h = _holder(st, l);
    _lockChanged(LockChange(id, LockChangeKind.acquired, h, previous: prevHolder, lan: info.lan));
    return (
      LockGrant(
        token: l.token,
        ttlMs: options.lockTtl.inMilliseconds,
        heartbeatMs: options.heartbeat.inMilliseconds,
      ),
      h,
    );
  }

  /// Renews the lock and updates `info`. `space_gone` if the space was
  /// deleted, `lock_lost` if the token is no longer the lock's.
  Future<LockHolder> heartbeat(
    Identity who,
    String id,
    String token,
    LockInfo? info, {
    String? ip,
  }) async {
    final st = _space(id);
    final l = st.lock;
    if (l == null || l.token != token) {
      throw const ApiError(ErrorCode.lockLost, 'the lock is no longer held by this session');
    }
    final wasStale = l.staleNotified;
    l
      ..beat(clock)
      ..name = who.name;
    // back after a silence: lock.json must no longer say it is expired
    var changed =
        wasStale || info != null && jsonEncode(info.toJson()) != jsonEncode(l.info.toJson());
    if (info != null) l.info = info;
    // the host may change address (ZeroTier network reconnected)
    if (ip != null && ip != l.ip) {
      l.ip = ip;
      changed = true;
    }
    if (changed) {
      await _persistLock(st);
      // during the write another may have taken the lock (forced takeover)
      if (!identical(st.lock, l)) {
        throw const ApiError(ErrorCode.lockLost, 'the lock is no longer held by this session');
      }
    }
    final h = _holder(st, l);
    _lockChanged(LockChange(id, LockChangeKind.renewed, h, lan: l.info.lan));
    return h;
  }

  /// Releases the lock with one's own token, or with [force]: anyone can
  /// remove an expired lock, only an admin a live one.
  Future<void> release(
    Identity who, {
    required bool admin,
    required String id,
    String? token,
    bool force = false,
    LockExpect? expect,
  }) async {
    final st = _space(id);
    final l = st.lock;
    if (l == null) return;
    var forced = false;
    if (token == null || token != l.token) {
      if (!force) {
        throw const ApiError(ErrorCode.lockLost, 'the lock is no longer held by this session');
      }
      // the lock is no longer the one the user confirmed: another took it in
      // the meantime, and that one is not removed blindly
      if (expect != null && !expect.matches(l)) throw _lockedBy(st, l);
      if (!l.isStale(clock, options.lockTtl) && !admin) {
        throw const ApiError(ErrorCode.forbidden, 'only an admin can release a live lock');
      }
      forced = true;
    }
    final h = _holder(st, l);
    st.lock = null;
    await _persistLock(st);
    events.publish(
      forced ? EventType.force : EventType.unlock,
      space: id,
      actor: who.name,
      data: {
        if (forced) 'from': l.name,
        if (forced) 'released': true,
        if (l.isPlay) 'durationMs': _duration(l),
        // lock for a load: the activity does not show it as a game
        if (!l.isPlay && l.info.action != null) 'action': l.info.action,
      },
    );
    _lockChanged(LockChange(id, forced ? LockChangeKind.forced : LockChangeKind.released, h));
  }

  LockHolder? lockSnapshot(String id) {
    final st = _spaces[id];
    final l = st?.lock;
    return st == null || l == null ? null : _holder(st, l);
  }

  /// LAN address declared by the host (only for the split-horizon DNS: it
  /// must never be returned).
  String? lockLan(String id) => _spaces[id]?.lock?.info.lan;

  /// Publishes `stale` once for each lock that has just gone past the TTL
  /// (runs every 5 seconds; a later heartbeat resets it).
  void checkStaleLocks() {
    for (final st in _spaces.values.toList()) {
      final l = st.lock;
      if (l == null || l.staleNotified || !l.isStale(clock, options.lockTtl)) continue;
      l.staleNotified = true;
      // restarting the hub must neither make it live again nor announce it again
      unawaited(
        _persistLock(st).catchError((Object e) => _log('hub: ${st.id}: lock.json not written: $e')),
      );
      events.publish(
        EventType.stale,
        space: st.id,
        data: {'holder': l.name, 'lastBeat': l.lastBeat},
      );
      _lockChanged(LockChange(st.id, LockChangeKind.stale, _holder(st, l)));
    }
  }

  /// The in-memory locks per space, for the port check.
  Iterable<(String, LockState)> lockStates() => [
    for (final s in _spaces.values)
      if (!s.deleted && s.lock != null) (s.id, s.lock!),
  ];

  /// In-memory state of a space, without mutex (DNS); null if it does not
  /// exist.
  SpaceState? peekSpace(String id) => _spaces[id]?.deleted == false ? _spaces[id] : null;

  // ---------------------------------------------------------------- push

  PushSession _push(Identity who, String pushId) {
    final p = _pushes[pushId];
    if (p == null || p.memberId != who.id) {
      if (_expired.contains(pushId)) {
        throw ApiError(ErrorCode.pushExpired, 'push $pushId expired');
      }
      throw ApiError(ErrorCode.notFound, 'push $pushId: not found');
    }
    if (_isExpired(p)) {
      unawaited(_dropPush(p, expired: true));
      throw ApiError(ErrorCode.pushExpired, 'push $pushId expired');
    }
    return p;
  }

  bool _isExpired(PushSession p) {
    final idle = clock.monoMs() - p.lastActivity;
    return switch (p.status) {
      PushStatus.open => idle > options.pushIdle.inMilliseconds,
      PushStatus.committed => idle > options.committedKeep.inMilliseconds,
    };
  }

  Future<void> _dropPush(PushSession p, {required bool expired}) async {
    if (_pushes.remove(p.id) == null) return;
    if (p.status == PushStatus.open) _sweepNeeded = true;
    if (expired && p.status == PushStatus.open) {
      _expired.add(p.id);
      if (_expired.length > 1000) _expired.remove(_expired.first);
    }
    try {
      await File('$pushesDir/${p.id}.json').delete();
    } on FileSystemException {
      // already gone
    }
  }

  /// Removes the expired sessions (runs every minute).
  Future<void> expirePushes() async {
    for (final p in _pushes.values.where(_isExpired).toList()) {
      await _dropPush(p, expired: true);
    }
  }

  /// Open sessions (tests and diagnostics).
  /// Blob hashes held in memory by all the push sessions (tests and
  /// diagnostics): only the open ones should weigh.
  int get pushHashesInMemory => _pushes.values.fold(0, (n, p) => n + p.sizes.length);

  int get openPushes => _pushes.values.where((p) => p.status == PushStatus.open).length;

  /// Starts a push. Checks in order: the space exists, valid paths (already
  /// done by the manifest decoder, and damaged files must be in the
  /// manifest), the token is the lock's, parent and parentDigest are the
  /// head, mass-delete guard, disk space.
  Future<PushStarted> begin(
    Identity who, {
    required bool admin,
    required String id,
    required PushBegin b,
  }) {
    final st = _space(id);
    if (b.kind == GenerationKind.restore) {
      throw const ApiError(
        ErrorCode.badRequest,
        'kind restore is reserved to the restore endpoint',
      );
    }
    for (final d in b.damaged) {
      if (b.manifest[d.path] == null) {
        throw ApiError(
          ErrorCode.badPath,
          'damaged file "${d.path}" is not in the manifest',
          details: {'path': d.path, 'reason': 'notInManifest'},
        );
      }
    }
    if (b.confirmMassDelete && !admin) {
      throw const ApiError(ErrorCode.forbidden, 'only an admin can confirm a mass delete');
    }
    for (final MapEntry(key: path, value: e) in b.manifest.files.entries) {
      for (final (h, size) in e.chunks?.map((c) => (c.h, c.size)) ?? [(e.h, e.size)]) {
        if (size > options.blobMax) {
          throw ApiError(
            ErrorCode.tooLarge,
            'blob $h of "$path" declares $size bytes, at most ${options.blobMax} are allowed',
            details: {'path': path, 'size': size, 'limit': options.blobMax},
          );
        }
      }
    }
    return st.mutex.run(() async {
      _space(id);
      final l = st.lock;
      if (l == null || l.token != b.lockToken) {
        if (l != null && !l.isStale(clock, options.lockTtl)) throw _lockedBy(st, l);
        throw ApiError(ErrorCode.locked, 'space $id: pushing needs the lock');
      }
      if (b.parent != st.headN || b.parentDigest != st.headDigest) {
        throw ApiError(
          ErrorCode.staleBase,
          'generation ${b.parent} is not the head of $id (head is ${st.headN})',
          details: {'head': st.headN, 'digest': st.headDigest},
        );
      }
      final eff = effectiveSettings(st);
      final total = st.headManifest.length;
      var removed = 0;
      for (final p in st.headManifest.files.keys) {
        if (b.manifest[p] == null) removed++;
      }
      if (total >= eff.massDeleteMinFiles &&
          removed > total * eff.massDeleteRatio &&
          !b.confirmMassDelete) {
        throw ApiError(
          ErrorCode.massDelete,
          'the push removes $removed of $total files',
          details: {'removed': removed, 'total': total},
        );
      }
      checkDisk();
      // at most N open sessions per member: the oldest is closed
      final mine =
          _pushes.values.where((p) => p.memberId == who.id && p.status == PushStatus.open).toList()
            ..sort((a, c) => a.lastActivity.compareTo(c.lastActivity));
      for (var i = 0; i <= mine.length - options.maxPushesPerMember; i++) {
        await _dropPush(mine[i], expired: true);
      }
      final p = PushSession(
        id: _randomId(16),
        space: id,
        memberId: who.id,
        author: who.name,
        lockToken: b.lockToken,
        parent: b.parent,
        parentDigest: b.parentDigest,
        message: b.message,
        kind: b.kind,
        createdAt: clock.wallMs(),
        lastActivity: clock.monoMs(),
        manifest: b.manifest,
        damaged: b.damaged,
      );
      // first it is registered (the GC sees it), then we look at what is missing
      _pushes[p.id] = p;
      _pin(p.sizes.keys);
      final missing = [
        for (final MapEntry(key: h, value: size) in p.sizes.entries)
          if (!blobs.hasSized(h, size)) h,
      ];
      try {
        // it contains the lock token: 0600 like lock.json
        await writeJsonAtomic('$pushesDir/${p.id}.json', p.toJson(), mode: 0x180);
      } catch (_) {
        _pushes.remove(p.id);
        rethrow;
      }
      l.name = who.name;
      return PushStarted(pushId: p.id, missing: missing, encodings: blobEncodings);
    });
  }

  /// Receives a blob of a push. True if it was written, false if it was
  /// already there. With [zstd] the body is the client's zstd frame, kept
  /// as it is ([BlobStore.putZstd]); otherwise the raw (or already
  /// gunzipped) bytes.
  Future<bool> upload(
    Identity who,
    String pushId,
    String hash,
    Stream<List<int>> body, {
    int contentLength = -1,
    bool zstd = false,
  }) async {
    final p = _push(who, pushId);
    if (p.status == PushStatus.committed) {
      // already in the generation: nothing to do. Sizes are no longer kept
      // after the commit: the body is discarded with a one-block cap
      await _drain(
        body,
        contentLength >= 0 && contentLength <= chunkMax ? contentLength : chunkMax,
      );
      return false;
    }
    final size = p.sizes[hash];
    if (size == null) {
      throw ApiError(ErrorCode.badRequest, 'blob $hash is not part of push $pushId');
    }
    if (contentLength > size) {
      throw ApiError(
        ErrorCode.tooLarge,
        'blob $hash: $contentLength bytes, the manifest declares $size',
        details: {'size': size},
      );
    }
    checkDisk();
    p.touch(clock);
    body = _idleLimited(body, hash);
    // a zstd frame is at most a few bytes longer than its content
    final cap = zstd ? size + 1024 : size;
    if (blobs.hasSized(hash, size)) {
      await _drain(body, cap);
      return false;
    }
    await blobs.uploads.acquire();
    try {
      p.touch(clock);
      if (blobs.hasSized(hash, size)) {
        await _drain(body, cap);
        return false;
      }
      final touched = body.map((c) {
        p.touch(clock);
        return c;
      });
      await (zstd ? blobs.putZstd(hash, size, touched) : blobs.put(hash, size, touched));
    } finally {
      blobs.uploads.release();
    }
    p.touch(clock);
    return true;
  }

  /// [body] that fails after [StoreOptions.uploadIdle] without data.
  Stream<List<int>> _idleLimited(Stream<List<int>> body, String hash) {
    final idle = options.uploadIdle;
    return body.timeout(
      idle,
      onTimeout: (sink) {
        _log('hub: upload of $hash stalled for ${idle.inSeconds} s, aborted');
        sink
          ..addError(ApiError(ErrorCode.badRequest, 'upload stalled for ${idle.inSeconds} s'))
          ..close();
      },
    );
  }

  Future<void> _drain(Stream<List<int>> body, int max) async {
    var n = 0;
    await for (final c in body) {
      n += c.length;
      if (n > max) {
        throw ApiError(ErrorCode.tooLarge, 'body larger than the declared $max bytes');
      }
    }
  }

  /// Atomic commit; idempotent: the same push returns the same generation
  /// (with `replay` true) without creating another.
  Future<(GenerationSummary, bool)> commit(Identity who, String pushId) {
    final p = _push(who, pushId);
    final st = _spaces[p.space];
    if (st == null || st.deleted) {
      throw ApiError(ErrorCode.spaceGone, 'space ${p.space} was deleted');
    }
    return st.mutex.run(() async {
      if (st.deleted) throw ApiError(ErrorCode.spaceGone, 'space ${p.space} was deleted');
      p.touch(clock);
      if (p.status == PushStatus.committed) return (p.result!, true);
      if (st.headPushId == p.id && st.headSummary != null) {
        // the head is already this push: response lost after a crash
        await _markCommitted(p, st.headSummary!);
        return (st.headSummary!, true);
      }
      final l = st.lock;
      if (l == null || l.token != p.lockToken) {
        throw const ApiError(ErrorCode.lockLost, 'the lock was lost before the commit');
      }
      if (p.parent != st.headN || p.parentDigest != st.headDigest) {
        throw ApiError(
          ErrorCode.staleBase,
          'generation ${p.parent} is no longer the head of ${st.id} (head is ${st.headN})',
          details: {'head': st.headN, 'digest': st.headDigest},
        );
      }
      final m = p.manifest!;
      final release = _hold(p.sizes.keys);
      final GenerationSummary s;
      try {
        final missing = [
          for (final MapEntry(key: h, value: size) in p.sizes.entries)
            if (!blobs.hasSized(h, size)) h,
        ];
        if (missing.isNotEmpty) {
          throw ApiError(
            ErrorCode.pushIncomplete,
            '${missing.length} blobs are still missing',
            details: {'missing': missing.take(1000).toList()},
          );
        }
        s = await _commitGeneration(
          st,
          who: who,
          manifest: m,
          message: p.message,
          kind: p.kind,
          damaged: p.damaged,
          pushId: p.id,
        );
      } finally {
        release();
      }
      // the generation is already the head: an error here does not undo the
      // commit, and after a restart headPushId is enough to recognize the push
      try {
        await _markCommitted(p, s);
      } catch (e) {
        _log('hub: push ${p.id}: commit state not written: $e');
      }
      l.name = who.name;
      events.publish(
        EventType.push,
        space: st.id,
        actor: who.name,
        data: {'n': s.n, 'kind': s.kind.name, 'stats': s.stats.toJson()},
      );
      scheduleMaintenance();
      return (s, false);
    });
  }

  Future<void> _markCommitted(PushSession p, GenerationSummary s) async {
    p
      ..status = PushStatus.committed
      ..result = s
      ..manifest = null
      ..sizes = const {};
    await writeJsonAtomic('$pushesDir/${p.id}.json', p.toJson(), mode: 0x180);
  }

  Future<void> abort(Identity who, String pushId) async {
    final p = _push(who, pushId);
    if (p.status == PushStatus.committed) return;
    await _dropPush(p, expired: false);
  }

  // ---------------------------------------------------------------- maintenance

  /// Schedules retention + GC after [StoreOptions.maintenanceDelay].
  void scheduleMaintenance() {
    _maintTimer?.cancel();
    _maintTimer = Timer(options.maintenanceDelay, () {
      _maintTimer = null;
      final f = maintenance().catchError(_maintenanceFailed);
      _maintRunning = f;
      f.whenComplete(() => _maintRunning = null).ignore();
    });
  }

  /// An automatic retention + GC that failed with an unexpected error (an
  /// I/O error while deleting, a full disk while writing head.json): it is
  /// logged and announced, at most once an hour, with a `gc.error` event
  /// carrying `error` instead of `generation`. The next commit tries again.
  MaintenanceReport _maintenanceFailed(Object e, StackTrace st) {
    _log('hub: retention/GC failed: $e\n$st');
    final now = clock.monoMs();
    if (now - _lastGcError >= const Duration(hours: 1).inMilliseconds) {
      _lastGcError = now;
      final msg = '$e';
      events.publish(
        EventType.gcError,
        data: {'error': msg.length > 300 ? '${msg.substring(0, 300)}…' : msg},
      );
    }
    return MaintenanceReport(error: '$e');
  }

  /// Generations to keep (retention): the head, the last keepLast, all those
  /// younger than keepHours and the most recent of each of the last keepDays
  /// calendar days (local time).
  static Set<int> retained(
    Map<int, int> tsByN, {
    required int head,
    required Settings s,
    required DateTime now,
  }) {
    final ns = tsByN.keys.toList()..sort();
    final keep = <int>{head, ...ns.where((n) => n > head)};
    keep.addAll(ns.skip(max(0, ns.length - s.keepLast)));
    final young = now.millisecondsSinceEpoch - s.keepHours * 3600 * 1000;
    final day0 = DateTime(now.year, now.month, now.day);
    final daily = <int, int>{};
    for (final n in ns) {
      final ts = tsByN[n]!;
      if (ts > young) keep.add(n);
      final t = DateTime.fromMillisecondsSinceEpoch(ts);
      final d = DateTime(t.year, t.month, t.day);
      // calendar days back from today (DST: rounded)
      final back = (day0.difference(d).inHours / 24).round();
      if (back >= 0 && back < s.keepDays) {
        final prev = daily[back];
        if (prev == null || tsByN[prev]! <= ts) daily[back] = n;
      }
    }
    keep.addAll(daily.values);
    return keep;
  }

  /// Retention rules of [st] according to settings [s] (already with the
  /// space's overrides).
  Set<int> _retainedBy(SpaceState st, List<int> ns, Settings s) {
    final ts = {for (final n in ns) n: st.summaries[n]?.ts ?? clock.wallMs()};
    return retained(ts, head: st.headN, s: s, now: clock.now());
  }

  Set<int> _retention(SpaceState st, List<int> ns) => _retainedBy(st, ns, effectiveSettings(st));

  /// Manual cleanup: the head and the last [keep].
  Set<int> Function(SpaceState, List<int>) _keepNewest(int keep) =>
      (st, ns) => {
        st.headN,
        ...ns.where((n) => n > st.headN),
        ...ns.skip(max(0, ns.length - keep)),
      };

  /// True if retention would delete at least one generation: the in-memory
  /// summaries alone say so, without reading the manifests.
  Future<bool> _retentionDeletes() async {
    for (final st in _spaces.values.toList()) {
      if (st.deleted) continue;
      final ns = await _genNumbers(st);
      final keep = {
        ..._retention(st, ns),
        for (final p in _pushes.values)
          if (p.space == st.id && p.status == PushStatus.open) p.parent,
      };
      if (ns.any((n) => n < st.headN && !keep.contains(n))) return true;
    }
    return false;
  }

  /// Computes what would remain: reads every generation of every space (an
  /// unreadable one stops everything, B-GC-05). The generations an open push
  /// starts from always stay; the blobs of open pushes and exports count as
  /// used. [only] limits the deletions to those spaces.
  Future<_GcPlan> _plan(_KeepFn keepFor, {Set<SpaceState>? only}) async {
    final plan = _GcPlan();
    for (final st in _spaces.values.toList()) {
      final ns = await _genNumbers(st);
      final inUse = {
        for (final p in _pushes.values)
          if (p.space == st.id && p.status == PushStatus.open) p.parent,
      };
      final keep = only == null || only.contains(st) ? {...keepFor(st, ns), ...inUse} : ns.toSet();
      final del = <int>[];
      for (final n in ns) {
        final StoredGeneration g;
        try {
          g = await _gen(st, n);
        } catch (e) {
          if (st.deleted) break;
          final msg = 'space ${st.id}: generation $n unreadable ($e)';
          _log('hub: GC suspended: $msg');
          events.publish(EventType.gcError, space: st.id, data: {'generation': n});
          return plan..error = msg;
        }
        if (keep.contains(n) || n >= st.headN) {
          plan.referenced.addAll(g.gen.manifest.blobs);
        } else {
          del.add(n);
          final d = plan.doomed.putIfAbsent(st, () => {});
          for (final e in g.gen.manifest.files.values) {
            final chunks = e.chunks;
            if (chunks == null) {
              d[e.h] = e.size;
            } else {
              for (final c in chunks) {
                d[c.h] = c.size;
              }
            }
          }
        }
      }
      if (!st.deleted) plan.rows[st] = (ns: ns, del: del);
    }
    for (final p in _pushes.values) {
      if (p.status == PushStatus.open) plan.referenced.addAll(p.sizes.keys);
    }
    for (final l in _leases) {
      plan.referenced.addAll(l);
    }
    return plan;
  }

  /// Deletes the plan's generations and then the blobs nothing uses any more:
  /// all those on disk ([sweepAll]) or only those of the deleted
  /// generations.
  Future<MaintenanceReport> _apply(_GcPlan plan, {required bool sweepAll}) async {
    final report = MaintenanceReport();
    for (final e in plan.rows.entries) {
      if (e.value.del.isEmpty) continue;
      final st = e.key;
      await st.mutex.run(() async {
        if (st.deleted) return;
        for (final n in e.value.del) {
          if (n >= st.headN) continue;
          await File(st.genPath(n)).delete();
          st.summaries.remove(n);
          report.generationsDeleted++;
        }
        await fsyncDir(st.generationsDir);
      });
    }
    final candidates = sweepAll
        ? await blobs.list()
        : {for (final d in plan.doomed.values) ...d.keys};
    for (final l in _leases) {
      plan.referenced.addAll(l);
    }
    var i = 0;
    for (final h in candidates) {
      if (plan.referenced.contains(h)) continue;
      // check and deletion in the same event-loop turn: a begin cannot slip
      // in between
      if (_pinned.contains(h) || _held.containsKey(h) || _leased(h)) continue;
      final len = blobs.storedLength(h);
      if (blobs.deleteSync(h)) {
        report
          ..blobsDeleted += 1
          ..bytesFreed += len;
      }
      if (++i % 200 == 0) await Future<void>.delayed(Duration.zero);
    }
    return report;
  }

  /// Runs [body] as a GC: pins the blobs used in the meantime.
  Future<T> _asGc<T>(Future<T> Function() body) => _maint.run(() async {
    _gcRunning = true;
    _pinned.clear();
    try {
      return await body();
    } finally {
      _gcRunning = false;
      _pinned.clear();
    }
  });

  /// Retention of all the spaces and then GC of the unreferenced blobs. If
  /// any generation is unreadable it deletes nothing.
  Future<MaintenanceReport> maintenance() async {
    final report = await _asGc(() async {
      if (!_sweepNeeded && !await _retentionDeletes()) return MaintenanceReport();
      _sweepNeeded = false;
      final plan = await _plan(_retention);
      if (plan.error != null) {
        _sweepNeeded = true;
        return MaintenanceReport(error: plan.error);
      }
      final MaintenanceReport r;
      try {
        r = await _apply(plan, sweepAll: true);
      } catch (_) {
        _sweepNeeded = true;
        rethrow;
      }
      if (r.generationsDeleted > 0 || r.blobsDeleted > 0) {
        events.publish(
          EventType.gc,
          data: {
            'generations': r.generationsDeleted,
            'blobs': r.blobsDeleted,
            'bytes': r.bytesFreed,
          },
        );
      }
      return r;
    });
    _refreshUsageSoon();
    return report;
  }

  _KeepFn _keepFor({int? keep, Map<String, Object>? history, SpaceState? target}) {
    if (keep != null) return _keepNewest(keep);
    if (history == null) return _retention;
    return (st, ns) {
      // draft rules: on the overrides of the given space, or in place of the
      // global ones for whoever has no rules of their own
      if (target != null) {
        final ov = Map.of(st.meta.overrides);
        final own = st.meta.overrides['history'];
        ov['history'] = {if (own is Map<String, Object?>) ...own, ...history};
        return _retainedBy(st, ns, settings.withOverrides(ov));
      }
      // whoever has history rules of their own keeps the current ones whole
      if (st.meta.overrides['history'] is Map) return _retention(st, ns);
      return _retainedBy(
        st,
        ns,
        settings.withValues('history', history).withOverrides(st.meta.overrides),
      );
    };
  }

  /// Preview of a cleanup (nothing is deleted): [keep] = last N, [history] =
  /// draft retention rules, neither = the current rules. [spaceId] limits it
  /// to one space.
  Future<GcPreview> gcPreview({int? keep, Map<String, Object>? history, String? spaceId}) async {
    final target = spaceId == null ? null : _space(spaceId);
    return _maint.run(() async {
      final plan = await _plan(
        _keepFor(keep: keep, history: history, target: target),
        only: target == null ? null : {target},
      );
      if (plan.error != null) throw ApiError(ErrorCode.internal, plan.error!);
      final rows = <GcPreviewRow>[];
      for (final e in plan.rows.entries) {
        final st = e.key;
        if (target != null && st != target) continue;
        rows.add(
          GcPreviewRow(
            id: st.id,
            name: st.meta.name,
            now: e.value.ns.length,
            after: e.value.ns.length - e.value.del.length,
            bytes: plan.bytesOf(st),
            ownRules: keep == null && st.meta.overrides['history'] is Map,
          ),
        );
      }
      rows.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return GcPreview(
        keep: keep,
        spaces: rows,
        now: rows.fold(0, (a, r) => a + r.now),
        after: rows.fold(0, (a, r) => a + r.after),
        bytes: plan.bytes,
      );
    });
  }

  /// Cleanup now (admin): [keep] = last N of every space, otherwise the
  /// retention rules. Always publishes `gc` with whoever asked for it.
  Future<GcReport> gc(Identity who, {int? keep, String? spaceId}) async {
    final target = spaceId == null ? null : _space(spaceId);
    final r = await _asGc(() async {
      final plan = await _plan(_keepFor(keep: keep), only: target == null ? null : {target});
      if (plan.error != null) throw ApiError(ErrorCode.internal, plan.error!);
      return _apply(plan, sweepAll: true);
    });
    events.publish(
      EventType.gc,
      space: target?.id,
      actor: who.name,
      data: {
        'generations': r.generationsDeleted,
        'blobs': r.blobsDeleted,
        'bytes': r.bytesFreed,
        'keep': ?keep,
      },
    );
    _refreshUsageSoon(force: true);
    return r.toReport();
  }

  void _checkDeletable(SpaceState st, int n) {
    if (n == st.headN) {
      throw ApiError(ErrorCode.isHead, 'generation $n is the head', details: {'generation': n});
    }
    if (n <= 0 || !st.summaries.containsKey(n)) throw _genNotFound(n);
  }

  _KeepFn _allBut(SpaceState target, int n) =>
      (st, ns) => st == target ? (ns.toSet()..remove(n)) : ns.toSet();

  /// Bytes that would be freed by deleting generation [n].
  Future<int> freedBy(String id, int n) async {
    final st = _space(id);
    _checkDeletable(st, n);
    return _maint.run(() async {
      final plan = await _plan(_allBut(st, n), only: {st});
      if (plan.error != null) throw ApiError(ErrorCode.internal, plan.error!);
      return plan.bytesOf(st);
    });
  }

  /// Deletes a generation that is not the head (B-GEN-15) and the blobs only
  /// it used. Irreversible.
  Future<({int deleted, int bytes})> deleteGeneration(Identity who, String id, int n) async {
    final st = _space(id);
    _checkDeletable(st, n);
    final r = await _asGc(() async {
      _checkDeletable(st, n);
      final plan = await _plan(_allBut(st, n), only: {st});
      if (plan.error != null) throw ApiError(ErrorCode.internal, plan.error!);
      if (plan.rows[st]?.del.contains(n) != true) {
        // an open push starts from there: it is not touched
        throw ApiError(
          ErrorCode.locked,
          'generation $n is in use by an open push',
          details: {'generation': n},
        );
      }
      return _apply(plan, sweepAll: false);
    });
    events.publish(
      EventType.generationDelete,
      space: id,
      actor: who.name,
      data: {'n': n, 'bytes': r.bytesFreed},
    );
    _refreshUsageSoon(force: true);
    return (deleted: n, bytes: r.bytesFreed);
  }

  // ---------------------------------------------------------------- disk usage

  HubUsage _emptyUsage() =>
      HubUsage(disk: diskInfo(), blobs: 0, dl: 0, spaces: const {}, computedAt: 0);

  void _refreshUsageSoon({bool force = false}) {
    if (!force && clock.monoMs() - _usageAt < options.usageEvery.inMilliseconds) return;
    unawaited(_computeUsage().then((_) {}, onError: (Object e) => _log('hub: disk usage: $e')));
  }

  /// `GET /usage`: the last computation (with the disk refreshed); if there
  /// is none yet, it computes it now.
  Future<HubUsage> usage() async {
    final u = _usage ?? await _computeUsage();
    return HubUsage(
      disk: diskInfo(),
      blobs: u.blobs,
      dl: u.dl,
      spaces: u.spaces,
      computedAt: u.computedAt,
    );
  }

  Future<HubUsage> _computeUsage() {
    final running = _usageRunning;
    if (running != null) return running;
    final f = _doComputeUsage();
    _usageRunning = f;
    return f.whenComplete(() => _usageRunning = null);
  }

  Future<HubUsage> _doComputeUsage() async {
    _usageAt = clock.monoMs();
    final sizes = <String, Map<String, int>>{};
    final info = <String, ({int gens, int? oldest, int logical})>{};
    for (final st in _spaces.values.toList()) {
      final mine = <String, int>{};
      var logical = 0;
      for (final n in st.summaries.keys.toList()) {
        if (st.deleted) break;
        try {
          final m = (await _gen(st, n)).gen.manifest;
          logical += m.totalSize;
          for (final e in m.files.values) {
            final chunks = e.chunks;
            if (chunks == null) {
              mine[e.h] = e.size;
            } else {
              for (final c in chunks) {
                mine[c.h] = c.size;
              }
            }
          }
        } catch (_) {
          // unreadable: the GC reports it, here it is skipped
        }
        await Future<void>.delayed(Duration.zero);
      }
      if (st.deleted) continue;
      sizes[st.id] = mine;
      info[st.id] = (
        gens: st.summaries.length,
        oldest: st.summaries.isEmpty ? null : st.summaries.firstKey(),
        logical: logical,
      );
    }
    var onDisk = 0;
    var i = 0;
    for (final h in await blobs.list()) {
      onDisk += blobs.storedLength(h); // 0 if deleted in the meantime
      if (++i % 500 == 0) await Future<void>.delayed(Duration.zero);
    }
    final now = clock.wallMs();
    final spaces = <String, SpaceUsage>{};
    for (final e in sizes.entries) {
      var referenced = 0, exclusive = 0;
      for (final b in e.value.entries) {
        referenced += b.value;
        if (!sizes.entries.any((o) => o.key != e.key && o.value.containsKey(b.key))) {
          exclusive += b.value;
        }
      }
      final inf = info[e.key]!;
      spaces[e.key] = SpaceUsage(
        generations: inf.gens,
        oldest: inf.oldest,
        logical: inf.logical,
        referenced: referenced,
        exclusive: exclusive,
        computedAt: now,
      );
    }
    var dl = 0;
    try {
      dl = await extras.dlBytes();
    } catch (_) {
      // /dl not readable: 0
    }
    final u = HubUsage(disk: diskInfo(), blobs: onDisk, dl: dl, spaces: spaces, computedAt: now);
    _usage = u;
    return u;
  }
}

/// Name of a space: 1–64 characters, without control characters.
String validateSpaceName(String name) {
  final n = name.trim();
  if (n.isEmpty || n.length > 64) {
    throw const ApiError(
      ErrorCode.badRequest,
      'name: must be 1 to 64 characters',
      details: {'field': 'name'},
    );
  }
  if (n.codeUnits.any((c) => c < 0x20 || c == 0x7f)) {
    throw const ApiError(
      ErrorCode.badRequest,
      'name: control characters are not allowed',
      details: {'field': 'name'},
    );
  }
  return n;
}

/// Own exclusions: at most 500 lines of at most 256 characters.
List<String> validateExclusions(List<String> ex) {
  if (ex.length > 500) {
    throw const ApiError(
      ErrorCode.badRequest,
      'exclusions: at most 500',
      details: {'field': 'exclusions'},
    );
  }
  final out = <String>[];
  for (final e in ex) {
    if (e.length > 256 || e.contains('\n') || e.contains('\r') || e.contains('\x00')) {
      throw ApiError(
        ErrorCode.badRequest,
        'exclusions: invalid pattern',
        details: {'field': 'exclusions', 'pattern': e},
      );
    }
    final t = e.trim();
    if (t.isNotEmpty) out.add(t);
  }
  return out;
}

/// Precondition of a forced action: the lock the user saw in the
/// confirmation (who holds it and since when).
final class LockExpect {
  const LockExpect(this.memberId, this.since);

  /// `expect` of a request body, or null if missing.
  static LockExpect? fromJson(Object? j) {
    if (j == null) return null;
    if (j is! Map || j['memberId'] is! String || j['since'] is! int) {
      throw const ApiError(ErrorCode.badRequest, 'expect: expected {memberId, since}');
    }
    return LockExpect(j['memberId'] as String, j['since'] as int);
  }

  final String memberId;
  final int since;

  bool matches(LockState l) => l.memberId == memberId && l.since == since;
}
