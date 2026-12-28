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
//
// This file holds the state, its loading and the shared helpers; every
// subject is an extension of HubStore in store/.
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

part 'store/disk.dart';
part 'store/settings.dart';
part 'store/spaces.dart';
part 'store/generations.dart';
part 'store/locks.dart';
part 'store/push.dart';
part 'store/maintenance.dart';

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
  /// Taken (also in place of a stale one).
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
  const LockChange(this.space, this.kind, this.holder);
  final String space;
  final LockChangeKind kind;
  final LockHolder holder;
}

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
}
