// World data in a space's HEAD: level.dat, server.properties, players, mods
// and icons, read from the store's blobs. A generation is immutable, so the
// result is kept per (space, digest): in memory (small LRU) and on disk
// under cache/world/<space>/<digest>.json, so a restart does not reread all
// the jars. A new digest invalidates by itself.
//
// The computation runs in the hub's isolate with async I/O, one computation
// per key at a time; only the large level.dat is decoded in a separate
// isolate (Isolate.run) so as not to stall the event loop. Every file has a
// size cap; jars are read with random access (central directory and a few
// entries), never whole.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:ms_protocol/ms_protocol.dart';

import '../jsonfile.dart';
import '../store.dart';
import 'blob_source.dart';

/// Read caps.
const _maxLevelDat = 16 << 20;
const _maxSmallFile = 4 << 20;
const _maxStatsFile = 1 << 20;
const _maxStatsFiles = 5000;
const _maxMods = 2000;
const _maxIcon = 512 << 10;
const _maxHistory = 100;
// 2: fabric.mod.json with raw newlines in strings is now readable
const _cacheVersion = 2;

/// A PNG icon ready to serve.
typedef Icon = ({Uint8List bytes, String etag});

/// The computation for one generation.
final class _Snap {
  _Snap({
    required this.n,
    required this.ts,
    required this.digest,
    required this.chip,
    required this.level,
    required this.properties,
    required this.modsBytes,
    required this.iconHash,
    required this.players,
    required this.mods,
    required this.modIcons,
  });

  factory _Snap.fromJson(Object? j) {
    final m = j! as Map<String, Object?>;
    if (m['v'] != _cacheVersion) throw const FormatException('cache: different version');
    return _Snap(
      n: m['n']! as int,
      ts: m['ts']! as int,
      digest: m['digest']! as String,
      chip: WorldChip.fromJson(m['chip']),
      level: m['level'] == null ? null : LevelInfo.fromJson(m['level']),
      properties: m['properties'] == null ? null : ServerProperties.fromJson(m['properties']),
      modsBytes: m['modsBytes']! as int,
      iconHash: m['iconHash'] as String?,
      players: [for (final p in m['players']! as List<Object?>) PlayerInfo.fromJson(p)],
      mods: [for (final x in m['mods']! as List<Object?>) ModInfo.fromJson(x)],
      modIcons: (m['modIcons']! as Map<String, Object?>).cast<String, String>(),
    );
  }

  final int n;
  final int ts;
  final String digest;
  final WorldChip chip;
  final LevelInfo? level;
  final ServerProperties? properties;
  final int modsBytes;

  /// Blob of server-icon.png, if it is an acceptable PNG.
  final String? iconHash;

  /// Without `online` (it depends on the live lock, computed per request).
  final List<PlayerInfo> players;
  final List<ModInfo> mods;

  /// Jar file -> path of the icon inside the jar.
  final Map<String, String> modIcons;

  Map<String, Object?> toJson() => {
    'v': _cacheVersion,
    'n': n,
    'ts': ts,
    'digest': digest,
    'chip': chip.toJson(),
    if (level != null) 'level': level!.toJson(),
    if (properties != null) 'properties': properties!.toJson(),
    'modsBytes': modsBytes,
    'iconHash': ?iconHash,
    'players': [for (final p in players) p.toJson()],
    'mods': [for (final x in mods) x.toJson()],
    'modIcons': modIcons,
  };
}

/// World metadata for the hub's spaces.
final class WorldMeta {
  WorldMeta(this._store, {int cacheEntries = 32, void Function(String)? log})
    : _max = cacheEntries,
      _log = log ?? ((m) => stderr.writeln(m));

  final HubStore _store;
  final int _max;
  final void Function(String) _log;
  final _lru = <String, _Snap>{};
  final _running = <String, Future<_Snap>>{};

  /// Last summary computed per space: answers while the new HEAD's one is
  /// being computed.
  /// Keyed with the version number: an old computation finishing later does
  /// not replace that of a newer version.
  final _lastChip = <String, (int, WorldChip)>{};
  final _icons = <String, Icon>{};

  // mod jars (path -> hash) of every generation already read: generations
  // do not change, so each new head reads a single manifest instead of
  // keeping up to a hundred whole ones in memory
  final _modHashes = <String, Map<String, String>>{};

  bool _closed = false;

  String get cacheDir => '${_store.root}/cache/world';

  /// Waits for the running computations; afterwards none starts in the
  /// background.
  Future<void> close() async {
    _closed = true;
    await Future.wait([for (final f in _running.values) f.then<void>((_) {}, onError: (_) {})]);
  }

  // ---------------------------------------------------------------- API

  /// `GET /spaces/{id}/world`.
  Future<WorldInfo> world(String space) async {
    final s = await _current(space);
    if (s == null) return const WorldInfo(n: 0, chip: WorldChip());
    return WorldInfo(
      n: s.n,
      chip: s.chip,
      level: s.level,
      properties: s.properties,
      modsBytes: s.modsBytes,
      players: s.players.length,
      icon: s.iconHash != null,
    );
  }

  /// `GET /spaces/{id}/players`: `online` from the live lock, by name.
  Future<PlayerList> players(String space) async {
    final s = await _current(space);
    if (s == null) return const PlayerList(n: 0, ts: 0, players: []);
    final lock = _store.lockSnapshot(space);
    final online = lock == null || lock.stale
        ? const <String>{}
        : {for (final p in lock.info.players) p.toLowerCase()};
    return PlayerList(
      n: s.n,
      ts: s.ts,
      players: [
        for (final p in s.players)
          if (p.name != null && online.contains(p.name!.toLowerCase()))
            PlayerInfo.fromJson({...p.toJson(), 'online': true})
          else
            p,
      ],
    );
  }

  /// `GET /spaces/{id}/mods`.
  Future<ModList> mods(String space) async {
    final s = await _current(space);
    if (s == null) return const ModList(n: 0, chip: WorldChip(), bytes: 0, mods: []);
    return ModList(n: s.n, chip: s.chip, bytes: s.modsBytes, mods: s.mods);
  }

  /// The HEAD's `server-icon.png`, if it is an acceptable PNG.
  Future<Icon?> icon(String space) async {
    final s = await _current(space);
    final h = s?.iconHash;
    if (h == null) return null;
    final key = 'srv/$h';
    final hit = _icons.remove(key);
    if (hit != null) return _icons[key] = hit;
    final g = await _store.generation(space, null);
    final e = g.manifest['server-icon.png'];
    if (e == null || e.h != h) return null;
    final b = await readManifestFile(_store.blobs, e, max: _maxIcon);
    if (b == null || !isPng(b)) return null;
    return _remember(key, (bytes: b, etag: h));
  }

  /// The icon of the mod [file] (jar name in `mods/`).
  Future<Icon?> modIcon(String space, String file) async {
    final s = await _current(space);
    final path = s?.modIcons[file];
    if (s == null || path == null) return null;
    final mod = s.mods.firstWhere((m) => m.file == file);
    final key = 'mod/${mod.h}/$path';
    final hit = _icons.remove(key);
    if (hit != null) return _icons[key] = hit;
    final g = await _store.generation(space, null);
    final e = g.manifest['mods/$file'];
    if (e == null || e.h != mod.h) return null;
    try {
      final jar = await ZipArchive.open(ManifestFileSource(_store.blobs, e));
      final b = jar == null ? null : await readModIcon(jar, path, max: _maxIcon);
      return b == null ? null : _remember(key, (bytes: b, etag: mod.h));
    } on FileSystemException {
      return null;
    }
  }

  /// Summary for the cards: from the cache, without waiting. If missing it
  /// starts the computation in the background and meanwhile returns that of
  /// the last computed version (null only if there is none): after a save
  /// the cards do not lose the Minecraft version and the mod count.
  WorldChip? chip(String space, String digest) {
    if (digest == emptyDigest) return null;
    final key = '$space/$digest';
    final hit = _lru[key];
    if (hit != null) return hit.chip;
    warm(space);
    return _lastChip[space]?.$2;
  }

  /// True if the summary of [digest] is not in the cache yet: [chip] is
  /// returning that of a previous version.
  bool pending(String space, String digest) =>
      digest != emptyDigest && !_lru.containsKey('$space/$digest');

  /// Starts the computation for [space]'s HEAD in the background (after a
  /// save, so it is ready for the next read).
  void warm(String space) {
    if (_closed) return;
    unawaited(
      _current(space).then<void>((_) {}, onError: (Object e) => _log('hub: world of $space: $e')),
    );
  }

  /// For tests: records the summary computed for version [n].
  void debugKeepChip(String space, int n, WorldChip chip) => _keepChip(space, n, chip);

  /// The fallback summary of [space] (for tests).
  WorldChip? debugLastChip(String space) => _lastChip[space]?.$2;

  void _keepChip(String space, int n, WorldChip chip) {
    final old = _lastChip[space];
    if (old == null || n >= old.$1) _lastChip[space] = (n, chip);
  }

  /// Forgets a deleted space (memory and on-disk cache).
  Future<void> forget(String space) async {
    _lru.removeWhere((k, _) => k.startsWith('$space/'));
    _lastChip.remove(space);
    try {
      await Directory('$cacheDir/$space').delete(recursive: true);
    } on FileSystemException {
      // already gone
    }
  }

  // ---------------------------------------------------------------- cache

  Icon _remember(String key, Icon v) {
    _icons[key] = v;
    while (_icons.length > 16) {
      _icons.remove(_icons.keys.first);
    }
    return v;
  }

  /// The computation for [space]'s current HEAD; null if the space has no
  /// generations yet. `not_found` if the space does not exist.
  Future<_Snap?> _current(String space) async {
    final head = await _store.generation(space, null);
    if (head.n == 0) return null;
    final key = '$space/${head.digest}';
    final hit = _lru.remove(key);
    if (hit != null) {
      _keepChip(space, head.n, hit.chip);
      return _lru[key] = hit;
    }
    final run = _running[key] ??= _load(space, head).whenComplete(() {
      // without braces whenComplete would wait on the removed future: itself
      _running.remove(key);
    });
    final s = await run;
    _lru.remove(key);
    _lru[key] = s;
    _keepChip(space, head.n, s.chip);
    while (_lru.length > _max) {
      _lru.remove(_lru.keys.first);
    }
    return s;
  }

  Future<_Snap> _load(String space, Generation head) async {
    final path = '$cacheDir/$space/${head.digest}.json';
    final cached = await tryReadJsonFile(path);
    if (cached != null) {
      try {
        return _Snap.fromJson(cached);
      } on Object {
        // old or damaged cache: recompute
      }
    }
    final s = await _compute(space, head);
    try {
      final dir = Directory('$cacheDir/$space');
      await dir.create(recursive: true);
      await writeJsonAtomic(path, s.toJson());
      // old generations are no longer needed
      await for (final f in dir.list()) {
        if (f is File && f.path != path && f.path.endsWith('.json')) await f.delete();
      }
    } on FileSystemException catch (e) {
      _log('hub: world cache of $space not written: $e');
    }
    return s;
  }

  // ---------------------------------------------------------------- computation

  Future<Uint8List?> _file(Manifest m, String path, int max) =>
      readManifestFile(_store.blobs, m[path], max: max);

  Future<_Snap> _compute(String space, Generation head) async {
    final m = head.manifest;
    final blobs = _store.blobs;
    final propsBytes = await _file(m, 'server.properties', _maxSmallFile);
    final props = propsBytes == null
        ? const <String, String>{}
        : parseProperties(utf8.decode(propsBytes, allowMalformed: true));
    final levelDir = levelFolder(props);

    Future<List<PlayerEntry>> entries(String p) async {
      final b = await _file(m, p, _maxSmallFile);
      return b == null ? const [] : parsePlayerEntries(b);
    }

    final whitelist = await entries('whitelist.json');
    final ops = await entries('ops.json');
    final cache = await entries('usercache.json');

    final level = await _level(m, levelDir);
    final chip = chipFromPaths(m.files.keys, mcVersion: level?.version, levelDir: levelDir);

    String? iconHash;
    final ie = m['server-icon.png'];
    if (ie != null && ie.size <= _maxIcon) {
      final b = await readManifestFile(blobs, ie, max: _maxIcon);
      if (b != null && isPng(b)) iconHash = ie.h;
    }

    // players: union of stats/, ops.json and whitelist.json
    final stats = <String, PlayerStats>{};
    final prefix = '$levelDir/stats/';
    for (final e in m.files.entries) {
      if (stats.length >= _maxStatsFiles) break;
      final p = e.key;
      if (!p.startsWith(prefix) || !p.endsWith('.json')) continue;
      final u = normalizeUuid(p.substring(prefix.length, p.length - 5));
      if (u == null) continue;
      final b = await readManifestFile(blobs, e.value, max: _maxStatsFile);
      final s = b == null ? null : parsePlayerStats(b);
      stats[u] = s ?? (playTicks: 0, deaths: 0, mobKills: 0, distanceCm: 0);
    }
    final names = <String, String>{};
    final lastSeen = <String, int>{};
    for (final e in [...whitelist, ...ops, ...cache]) {
      if (e.name != null) names[e.uuid] = e.name!; // usercache wins, then ops
      if (e.expiresOn != null) lastSeen[e.uuid] = lastSeenFromExpiry(e.expiresOn!);
    }
    final opOf = {for (final o in ops) o.uuid: o};
    final wl = {for (final w in whitelist) w.uuid};
    final uuids = {...stats.keys, ...opOf.keys, ...wl};
    final players = [
      for (final u in uuids)
        PlayerInfo(
          uuid: u,
          name: names[u],
          op: opOf.containsKey(u),
          opLevel: opOf[u]?.level,
          whitelisted: wl.contains(u),
          lastSeen: lastSeen[u],
          playTicks: stats[u]?.playTicks ?? 0,
          deaths: stats[u]?.deaths ?? 0,
          mobKills: stats[u]?.mobKills ?? 0,
          distanceCm: stats[u]?.distanceCm ?? 0,
        ),
    ]..sort((a, b) => b.playTicks.compareTo(a.playTicks));

    final mods = await _mods(space, head);
    return _Snap(
      n: head.n,
      ts: head.summary.ts,
      digest: head.digest,
      chip: chip,
      level: level,
      properties: propsBytes == null
          ? null
          : serverPropertiesInfo(
              props,
              whitelistCount: whitelist.isEmpty && m['whitelist.json'] == null
                  ? null
                  : whitelist.length,
            ),
      modsBytes: mods.$1.fold(0, (a, x) => a + x.size),
      iconHash: iconHash,
      players: players,
      mods: mods.$1,
      modIcons: mods.$2,
    );
  }

  Future<LevelInfo?> _level(Manifest m, String levelDir) async {
    final b = await _file(m, '$levelDir/level.dat', _maxLevelDat);
    if (b == null) return null;
    LevelInfo l;
    try {
      // a large level.dat (mod registries) is decoded separately
      l = b.length > (256 << 10) ? await Isolate.run(() => parseLevelDat(b)) : parseLevelDat(b);
    } on Object {
      return null;
    }
    if (l.seed != null) return l;
    final wg = await _file(m, '$levelDir/data/minecraft/world_gen_settings.dat', _maxSmallFile);
    final seed = wg == null ? null : parseWorldGenSeed(wg);
    if (seed == null) return l;
    return LevelInfo.fromJson({...l.toJson(), 'seed': seed});
  }

  /// Mods of the HEAD and the paths of their valid icons.
  Future<(List<ModInfo>, Map<String, String>)> _mods(String space, Generation head) async {
    final jars = [
      for (final e in head.manifest.files.entries)
        if (_isModJar(e.key)) (file: e.key.substring(5), entry: e.value),
    ];
    if (jars.isEmpty) return (const <ModInfo>[], const <String, String>{});
    if (jars.length > _maxMods) jars.removeRange(_maxMods, jars.length);

    // changed: against the previous generation; since/updated over the kept
    // generations, from the most recent backwards
    final parent = await _modsOf(space, head.summary.parent);
    final older = <(int, Map<String, String>)>[];
    final hist = _store.history(space, before: head.n, limit: _maxHistory);
    for (final j in hist['generations']! as List<Object?>) {
      final g = GenerationSummary.fromJson(j);
      final x = await _modsOf(space, g.n);
      if (x != null) older.add((g.n, x));
    }

    final out = <ModInfo>[];
    final icons = <String, String>{};
    for (final j in jars) {
      final path = 'mods/${j.file}';
      var since = head.n, updated = head.n;
      var same = true;
      for (final (n, om) in older) {
        final e = om[path];
        if (e == null) break;
        since = n;
        if (same && e == j.entry.h) {
          updated = n;
        } else {
          same = false;
        }
      }
      final pe = parent?[path];
      final changed = parent == null ? head.summary.parent == 0 : (pe == null || pe != j.entry.h);

      ModMeta? meta;
      var icon = false;
      try {
        final jar = await ZipArchive.open(ManifestFileSource(_store.blobs, j.entry));
        if (jar != null) {
          meta = await readModMeta(jar);
          final ip = meta?.iconPath;
          if (ip != null && await readModIcon(jar, ip, max: _maxIcon) != null) {
            icon = true;
            icons[j.file] = ip;
          }
        }
      } on FileSystemException {
        meta = null;
      }
      out.add(
        ModInfo(
          file: j.file,
          size: j.entry.size,
          h: j.entry.h,
          id: meta?.id,
          name: meta?.name,
          version: meta?.version,
          loader: meta?.loader,
          mcVersion: meta?.mcVersion,
          authors: meta?.authors ?? const [],
          description: meta?.description,
          homepage: meta?.homepage,
          license: meta?.license,
          icon: icon,
          since: since,
          updated: updated,
          changed: changed,
        ),
      );
    }
    out.sort((a, b) {
      final c = (a.name ?? a.file).toLowerCase().compareTo((b.name ?? b.file).toLowerCase());
      return c != 0 ? c : a.file.compareTo(b.file);
    });
    return (out, icons);
  }

  static bool _isModJar(String path) =>
      path.startsWith('mods/') &&
      !path.substring(5).contains('/') &&
      path.toLowerCase().endsWith('.jar');

  /// Mod jars of generation [n] (null if missing or unreadable).
  Future<Map<String, String>?> _modsOf(String space, int n) async {
    final k = '$space/$n';
    final hit = _modHashes[k];
    if (hit != null) return hit;
    final g = await _gen(space, n);
    if (g == null) return null;
    final m = {
      for (final e in g.manifest.files.entries)
        if (_isModJar(e.key)) e.key: e.value.h,
    };
    // cap: a few spaces with a hundred generations each
    if (_modHashes.length >= 2000) _modHashes.remove(_modHashes.keys.first);
    return _modHashes[k] = m;
  }

  Future<Generation?> _gen(String space, int n) async {
    if (n <= 0) return null;
    try {
      return await _store.generation(space, n);
    } on ApiError {
      return null;
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }
}
