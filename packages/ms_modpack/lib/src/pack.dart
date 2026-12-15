// A server's modpack file: minesync-pack.json at the root of the server
// folder, synced by the hub like any other file (so with the generation
// history). It describes the Minecraft version, the loader and each mod with
// hash, side and source. Format in docs/design/modpack.md.
//
// Canonical encoding: keys in fixed order, mods in path order, two-space
// indent and a final "\n". The same pack always gives the same bytes, so
// the file changes (and creates a generation) only if something really
// changes.
import 'dart:collection';
import 'dart:convert';

import 'package:ms_protocol/ms_protocol.dart';

/// Name of the pack file at the server root.
const String packFileName = 'minesync-pack.json';

/// Folder (at the server root) of the files only for the players: client-only
/// mods and the `client-overrides/` of a `.mrpack`. The server ignores it.
const String clientOverridesDir = 'client-overrides';

/// Suffix of a disabled mod: the file stays but the loader does not load it.
const String disabledSuffix = '.disabled';

/// Version of the file format.
const int packFormat = 1;

final _sha1Re = RegExp(r'^[0-9a-f]{40}$');
final _sha512Re = RegExp(r'^[0-9a-f]{128}$');
final _idRe = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

/// True if [h] is a lowercase hexadecimal SHA-1.
bool isSha1(String h) => _sha1Re.hasMatch(h);

/// True if [h] is a lowercase hexadecimal SHA-512.
bool isSha512(String h) => _sha512Re.hasMatch(h);

/// Where a mod is needed.
enum PackSide {
  client,
  server,
  both;

  /// Must be installed on the server.
  bool get onServer => this != client;

  /// Goes in the players' package.
  bool get onClient => this != server;

  static PackSide parse(Object? v) => values.firstWhere(
    (e) => e.name == v,
    orElse: () => throw FormatException('unknown side: $v'),
  );
}

/// Where a mod comes from.
enum PackSource {
  /// Modrinth project: it is updated and recognized by hash.
  modrinth,

  /// CurseForge file: reference only (page, id), never updated by
  /// MineSync.
  curseforge,

  /// Unrecognized jar or taken from any URL: it stays as it is, never
  /// updated.
  manual;

  static PackSource parse(Object? v) => values.firstWhere(
    (e) => e.name == v,
    orElse: () => throw FormatException('unknown source: $v'),
  );
}

/// Reference to a CurseForge file.
final class CurseForgeRef {
  const CurseForgeRef({this.projectId, this.fileId, this.pageUrl, this.allowDistribution = false});

  factory CurseForgeRef.fromJson(Object? j) {
    final m = _obj(j, 'curseforge');
    final page = _optStr(m, 'pageUrl');
    if (page != null && !isHttpsUrl(page, allowHttp: true)) {
      throw FormatException('invalid curseforge.pageUrl: $page');
    }
    return CurseForgeRef(
      projectId: _optInt(m, 'projectId'),
      fileId: _optInt(m, 'fileId'),
      pageUrl: page,
      allowDistribution: m['allowDistribution'] == true,
    );
  }

  final int? projectId;
  final int? fileId;

  /// Page of the file or project, for manual download.
  final String? pageUrl;

  /// The author allows other apps to download and redistribute it. If
  /// false the jar never goes in the players' package: everyone
  /// downloads it from the page.
  final bool allowDistribution;

  Map<String, Object?> toJson() => {
    'projectId': ?projectId,
    'fileId': ?fileId,
    'pageUrl': ?pageUrl,
    if (allowDistribution) 'allowDistribution': true,
  };

  @override
  bool operator ==(Object other) =>
      other is CurseForgeRef &&
      other.projectId == projectId &&
      other.fileId == fileId &&
      other.pageUrl == pageUrl &&
      other.allowDistribution == allowDistribution;

  @override
  int get hashCode => Object.hash(projectId, fileId, pageUrl, allowDistribution);
}

/// True if [s] is an absolute https URL (or http with [allowHttp]) with host.
bool isHttpsUrl(String s, {bool allowHttp = false}) {
  final u = Uri.tryParse(s);
  if (u == null || !u.hasAuthority || u.host.isEmpty) return false;
  if (s.codeUnits.any((c) => c <= 0x20 || c == 0x7f)) return false;
  return u.scheme == 'https' || (allowHttp && u.scheme == 'http');
}

/// Checks the path of a mod in the instance (`mods/x.jar`): valid for
/// ms_protocol, not inside the pack's special folders, without the
/// disabled-mod suffix. Null if fine, otherwise the reason.
String? checkModPath(String path) {
  final p = checkPath(path);
  if (p != null) return p.name;
  final lower = path.toLowerCase();
  if (lower == packFileName) return 'packFile';
  if (lower.startsWith('$clientOverridesDir/') ||
      lower.startsWith('overrides/') ||
      lower.startsWith('server-overrides/')) {
    return 'overridesDir';
  }
  if (lower.endsWith(disabledSuffix)) return 'disabledSuffix';
  return null;
}

/// A mod (or another downloadable file: resource pack, shader) of the pack.
final class PackMod {
  PackMod({
    required this.path,
    required this.sha1,
    required this.sha512,
    required this.size,
    this.name,
    this.side = PackSide.both,
    this.optional = false,
    this.source = PackSource.manual,
    this.pinned = false,
    this.disabled = false,
    this.auto = false,
    List<String> downloads = const [],
    this.projectId,
    this.versionId,
    this.versionNumber,
    List<String> requires = const [],
    this.curseforge,
  }) : downloads = List.unmodifiable(downloads),
       requires = List.unmodifiable({...requires}.toList()..sort()) {
    final bad = checkModPath(path);
    if (bad != null) throw FormatException('invalid mod path ($bad): $path');
    if (!isSha1(sha1)) throw FormatException('$path: invalid sha1');
    if (!isSha512(sha512)) throw FormatException('$path: invalid sha512');
    if (size < 0) throw FormatException('$path: negative size');
    for (final d in this.downloads) {
      if (!isHttpsUrl(d)) throw FormatException('$path: invalid download URL: $d');
    }
    for (final id in [?projectId, ?versionId, ...this.requires]) {
      if (!_idRe.hasMatch(id)) throw FormatException('$path: invalid id: $id');
    }
    if (source == PackSource.modrinth && (projectId == null || versionId == null)) {
      throw FormatException('$path: a Modrinth mod needs projectId and versionId');
    }
  }

  factory PackMod.fromJson(Object? j) {
    final m = _obj(j, 'mod');
    final cf = m['curseforge'];
    return PackMod(
      path: _str(m, 'path'),
      name: _optStr(m, 'name'),
      sha1: _str(m, 'sha1'),
      sha512: _str(m, 'sha512'),
      size: _int(m, 'size'),
      side: PackSide.parse(m['side'] ?? 'both'),
      optional: m['optional'] == true,
      source: PackSource.parse(m['source'] ?? 'manual'),
      pinned: m['pinned'] == true,
      disabled: m['disabled'] == true,
      auto: m['auto'] == true,
      downloads: _strings(m, 'downloads'),
      projectId: _optStr(m, 'projectId'),
      versionId: _optStr(m, 'versionId'),
      versionNumber: _optStr(m, 'versionNumber'),
      requires: _strings(m, 'requires'),
      curseforge: cf == null ? null : CurseForgeRef.fromJson(cf),
    );
  }

  /// Path in the game instance, like `files[].path` of a `.mrpack`
  /// (`mods/x.jar`, `resourcepacks/y.zip`).
  final String path;

  /// Name to show (project title), if known.
  final String? name;
  final String sha1;
  final String sha512;
  final int size;
  final PackSide side;

  /// Optional for the players (each one chooses on their PC). On the server a
  /// `both` or `server` mod is always installed.
  final bool optional;
  final PackSource source;

  /// Locked to the current version: «Update all» skips it.
  final bool pinned;

  /// Disabled: the file stays (with [disabledSuffix]) but is not loaded, and
  /// does not go in the players' package.
  final bool disabled;

  /// Added by MineSync as a required dependency of another one.
  final bool auto;

  /// https URL to download the file from (Modrinth: the CDN).
  final List<String> downloads;
  final String? projectId;
  final String? versionId;

  /// Readable version number (`6.0.8`).
  final String? versionNumber;

  /// Projects (Modrinth ids) required by this version: needed to know who
  /// depends on whom even without network.
  final List<String> requires;
  final CurseForgeRef? curseforge;

  /// File name.
  String get file => path.substring(path.lastIndexOf('/') + 1);

  /// Where the file is in the server folder, if enabled: client-only mods
  /// are under [clientOverridesDir] so that the server does not load
  /// them.
  String get location => side == PackSide.client ? '$clientOverridesDir/$path' : path;

  /// Where the file is now, taking [disabled] into account.
  String get diskLocation => disabled ? '$location$disabledSuffix' : location;

  /// Identity key in the pack: the Modrinth project if there is one,
  /// otherwise the path (lowercase).
  String get key => projectId != null ? 'mr:$projectId' : 'path:${path.toLowerCase()}';

  PackMod copyWith({
    String? path,
    String? name,
    String? sha1,
    String? sha512,
    int? size,
    PackSide? side,
    bool? optional,
    PackSource? source,
    bool? pinned,
    bool? disabled,
    bool? auto,
    List<String>? downloads,
    String? projectId,
    String? versionId,
    String? versionNumber,
    List<String>? requires,
    CurseForgeRef? curseforge,
  }) => PackMod(
    path: path ?? this.path,
    name: name ?? this.name,
    sha1: sha1 ?? this.sha1,
    sha512: sha512 ?? this.sha512,
    size: size ?? this.size,
    side: side ?? this.side,
    optional: optional ?? this.optional,
    source: source ?? this.source,
    pinned: pinned ?? this.pinned,
    disabled: disabled ?? this.disabled,
    auto: auto ?? this.auto,
    downloads: downloads ?? this.downloads,
    projectId: projectId ?? this.projectId,
    versionId: versionId ?? this.versionId,
    versionNumber: versionNumber ?? this.versionNumber,
    requires: requires ?? this.requires,
    curseforge: curseforge ?? this.curseforge,
  );

  /// Canonical encoding: keys in fixed order, default fields omitted.
  Map<String, Object?> toJson() => {
    'path': path,
    'name': ?name,
    'side': side.name,
    if (optional) 'optional': true,
    'source': source.name,
    'projectId': ?projectId,
    'versionId': ?versionId,
    'versionNumber': ?versionNumber,
    'size': size,
    'sha1': sha1,
    'sha512': sha512,
    if (downloads.isNotEmpty) 'downloads': downloads,
    if (requires.isNotEmpty) 'requires': requires,
    if (curseforge != null) 'curseforge': curseforge!.toJson(),
    if (pinned) 'pinned': true,
    if (disabled) 'disabled': true,
    if (auto) 'auto': true,
  };

  @override
  bool operator ==(Object other) =>
      other is PackMod && jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;

  @override
  String toString() => 'PackMod($path, ${source.name}, ${side.name})';
}

/// A server's pack, immutable.
final class Pack {
  Pack._(
    this.name,
    this.mcVersion,
    this.loader,
    this.loaderVersion,
    this._mods,
    this.shared,
    this.updatedAt,
  );

  /// Builds and validates: loader not `paper`, loader version unless
  /// vanilla, unique mod paths and locations (case-insensitive),
  /// non-empty [shared] patterns.
  factory Pack({
    String? name,
    required String mcVersion,
    required Loader loader,
    String? loaderVersion,
    Iterable<PackMod> mods = const [],
    Iterable<String> shared = const [],
    int? updatedAt,
  }) {
    if (mcVersion.trim().isEmpty || mcVersion.trim() != mcVersion) {
      throw FormatException('invalid Minecraft version: "$mcVersion"');
    }
    if (loader == Loader.paper) throw const FormatException('paper is not a mod loader');
    if (loader == Loader.vanilla && loaderVersion != null) {
      throw const FormatException('vanilla has no loader version');
    }
    if (loader != Loader.vanilla && (loaderVersion == null || loaderVersion.trim().isEmpty)) {
      throw FormatException('${loader.name}: missing loader version');
    }
    final byPath = SplayTreeMap<String, PackMod>(comparePaths);
    final locations = <String>{};
    final keys = <String>{};
    for (final m in mods) {
      if (byPath.containsKey(m.path) || !locations.add(caseFoldKey(m.location))) {
        throw FormatException('duplicate mod: ${m.path}');
      }
      if (!keys.add(m.key)) throw FormatException('duplicate project: ${m.projectId}');
      byPath[m.path] = m;
    }
    final paths = caseCollisions(byPath.keys);
    if (paths.isNotEmpty) throw FormatException('duplicate mod: ${paths.first.$2}');
    final sh = [
      for (final s in shared)
        if (s.trim().isEmpty) throw const FormatException('empty pattern in shared') else s.trim(),
    ];
    return Pack._(
      name,
      mcVersion,
      loader,
      loaderVersion,
      List.unmodifiable(byPath.values),
      List.unmodifiable(sh),
      updatedAt,
    );
  }

  factory Pack.fromJson(Object? j) {
    final m = _obj(j, 'pack');
    final f = m['format'];
    if (f != packFormat) throw FormatException('unsupported pack format: $f');
    final mods = m['mods'];
    if (mods != null && mods is! List<Object?>) {
      throw const FormatException('mods: expected a list');
    }
    return Pack(
      name: _optStr(m, 'name'),
      mcVersion: _str(m, 'minecraft'),
      loader: Loader.parse(m['loader']),
      loaderVersion: _optStr(m, 'loaderVersion'),
      mods: [for (final x in (mods as List<Object?>?) ?? const []) PackMod.fromJson(x)],
      shared: _strings(m, 'shared'),
      updatedAt: _optInt(m, 'updatedAt'),
    );
  }

  /// Reads the text of `minesync-pack.json`. [FormatException] if invalid.
  factory Pack.decode(String text) {
    final Object? j;
    try {
      j = jsonDecode(text);
    } on FormatException catch (e) {
      throw FormatException('minesync-pack.json is not JSON: ${e.message}');
    }
    return Pack.fromJson(j);
  }

  /// Name of the pack (usually the server's), optional.
  final String? name;
  final String mcVersion;
  final Loader loader;

  /// Null only for vanilla.
  final String? loaderVersion;
  final List<PackMod> _mods;

  /// Patterns (ms_protocol exclusion syntax) of the server files that also
  /// go to the players, like the `.mrpack` `overrides/` (e.g. `config/**`).
  final List<String> shared;

  /// Last modification (ms), if the writer records it. It is part of the
  /// bytes: whoever does not want new generations for nothing leaves it as is.
  final int? updatedAt;

  /// Mods in path order.
  List<PackMod> get mods => _mods;

  PackMod? byPath(String path) {
    final k = caseFoldKey(path);
    return _mods.where((m) => caseFoldKey(m.path) == k).firstOrNull;
  }

  PackMod? byProject(String projectId) => _mods.where((m) => m.projectId == projectId).firstOrNull;

  PackMod? byKey(String key) => _mods.where((m) => m.key == key).firstOrNull;

  /// The mod at [location] of the server folder (even if disabled).
  PackMod? byLocation(String location) {
    final k = caseFoldKey(location);
    return _mods
        .where((m) => caseFoldKey(m.location) == k || caseFoldKey(m.diskLocation) == k)
        .firstOrNull;
  }

  /// The active mods for a side.
  Iterable<PackMod> active(PackSide side) => _mods.where(
    (m) =>
        !m.disabled &&
        switch (side) {
          PackSide.client => m.side.onClient,
          PackSide.server => m.side.onServer,
          PackSide.both => true,
        },
  );

  Pack copyWith({
    String? name,
    String? mcVersion,
    Loader? loader,
    String? loaderVersion,
    bool clearLoaderVersion = false,
    Iterable<PackMod>? mods,
    Iterable<String>? shared,
    int? updatedAt,
  }) => Pack(
    name: name ?? this.name,
    mcVersion: mcVersion ?? this.mcVersion,
    loader: loader ?? this.loader,
    loaderVersion: clearLoaderVersion ? null : (loaderVersion ?? this.loaderVersion),
    mods: mods ?? _mods,
    shared: shared ?? this.shared,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  /// Replaces (by [PackMod.key]) or adds the given mods.
  Pack withMods(Iterable<PackMod> put) {
    final out = {for (final m in _mods) m.key: m};
    for (final m in put) {
      out[m.key] = m;
    }
    return copyWith(mods: out.values);
  }

  /// Removes the mods with the given keys.
  Pack withoutKeys(Iterable<String> keys) {
    final k = keys.toSet();
    return copyWith(mods: _mods.where((m) => !k.contains(m.key)));
  }

  Map<String, Object?> toJson() => {
    'format': packFormat,
    'name': ?name,
    'minecraft': mcVersion,
    'loader': loader.name,
    'loaderVersion': ?loaderVersion,
    'updatedAt': ?updatedAt,
    if (shared.isNotEmpty) 'shared': shared,
    'mods': [for (final m in _mods) m.toJson()],
  };

  /// Canonical text of the file (UTF-8, final "\n").
  String encode() => '${const JsonEncoder.withIndent('  ').convert(toJson())}\n';

  /// Canonical bytes of the file.
  List<int> encodeBytes() => utf8.encode(encode());

  @override
  bool operator ==(Object other) => other is Pack && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}

/// What changed between two packs, for the «changes to apply» bar and for
/// the summary before uploading. Mods are compared by [PackMod.key].
final class PackDiff {
  factory PackDiff(Pack from, Pack to) {
    final a = {for (final m in from.mods) m.key: m};
    final b = {for (final m in to.mods) m.key: m};
    final added = <PackMod>[], removed = <PackMod>[];
    final updated = <(PackMod, PackMod)>[], toggled = <(PackMod, PackMod)>[];
    final other = <(PackMod, PackMod)>[];
    for (final m in to.mods) {
      final old = a[m.key];
      if (old == null) {
        added.add(m);
      } else if (old.sha1 != m.sha1 || old.versionId != m.versionId) {
        updated.add((old, m));
      } else if (old.disabled != m.disabled) {
        toggled.add((old, m));
      } else if (old != m) {
        other.add((old, m));
      }
    }
    for (final m in from.mods) {
      if (!b.containsKey(m.key)) removed.add(m);
    }
    return PackDiff._(
      mcVersion: from.mcVersion == to.mcVersion ? null : (from.mcVersion, to.mcVersion),
      loader: from.loader == to.loader && from.loaderVersion == to.loaderVersion
          ? null
          : ((from.loader, from.loaderVersion), (to.loader, to.loaderVersion)),
      added: added,
      removed: removed,
      updated: updated,
      toggled: toggled,
      changed: other,
      sharedChanged: from.shared.join('\n') != to.shared.join('\n'),
    );
  }

  PackDiff._({
    required this.mcVersion,
    required this.loader,
    required this.added,
    required this.removed,
    required this.updated,
    required this.toggled,
    required this.changed,
    required this.sharedChanged,
  });

  /// (before, after) if the Minecraft version changes.
  final (String, String)? mcVersion;

  /// ((loader, version) before, after) if the loader or its version changes.
  final ((Loader, String?), (Loader, String?))? loader;
  final List<PackMod> added;
  final List<PackMod> removed;

  /// (before, after): different file (version or hash).
  final List<(PackMod, PackMod)> updated;

  /// (before, after): only enabled or disabled.
  final List<(PackMod, PackMod)> toggled;

  /// (before, after): other fields (side, optional, locked, name, URL).
  final List<(PackMod, PackMod)> changed;
  final bool sharedChanged;

  bool get isEmpty =>
      mcVersion == null &&
      loader == null &&
      added.isEmpty &&
      removed.isEmpty &&
      updated.isEmpty &&
      toggled.isEmpty &&
      changed.isEmpty &&
      !sharedChanged;

  /// Changes that touch files (download, remove, rename, move).
  bool get touchesFiles =>
      added.isNotEmpty ||
      removed.isNotEmpty ||
      updated.isNotEmpty ||
      toggled.isNotEmpty ||
      changed.any((c) => c.$1.location != c.$2.location);
}

/// A file found in the server folder (computed by lib/io.dart).
final class LocalFile {
  const LocalFile({required this.path, required this.size, required this.sha1, this.sha512});

  /// Path relative to the server root, with "/".
  final String path;
  final int size;
  final String sha1;
  final String? sha512;
}

/// Comparison between the pack and the jars actually present.
final class PackCheck {
  const PackCheck({required this.missing, required this.mismatched, required this.untracked});

  /// Pack mods whose file is missing (in [PackMod.diskLocation]).
  final List<PackMod> missing;

  /// Pack mods whose file is there but with another SHA-1 (replaced by hand).
  final List<(PackMod, LocalFile)> mismatched;

  /// Present jars that the pack does not know.
  final List<LocalFile> untracked;

  bool get isClean => missing.isEmpty && mismatched.isEmpty && untracked.isEmpty;
}

/// True if [path] (relative to the server root) is a file the pack should
/// know: a jar in `mods/` or `client-overrides/mods/` (even disabled), at
/// the first level.
bool isModLocation(String path) {
  final l = path.toLowerCase();
  final file = l.endsWith(disabledSuffix) ? l.substring(0, l.length - disabledSuffix.length) : l;
  if (!file.endsWith('.jar')) return false;
  final parts = file.split('/');
  return (parts.length == 2 && parts[0] == 'mods') ||
      (parts.length == 3 && parts[0] == clientOverridesDir && parts[1] == 'mods');
}

/// Compares [pack] with the files [files] of the server folder (at least
/// those for which [isModLocation] is true are needed).
PackCheck checkPack(Pack pack, Iterable<LocalFile> files) {
  final byLoc = <String, LocalFile>{for (final f in files) caseFoldKey(f.path): f};
  final missing = <PackMod>[];
  final mismatched = <(PackMod, LocalFile)>[];
  final known = <String>{};
  for (final m in pack.mods) {
    final k = caseFoldKey(m.diskLocation);
    known.add(k);
    final f = byLoc[k];
    if (f == null) {
      missing.add(m);
    } else if (f.sha1 != m.sha1 || f.size != m.size) {
      mismatched.add((m, f));
    }
  }
  final untracked = [
    for (final f in files)
      if (isModLocation(f.path) && !known.contains(caseFoldKey(f.path))) f,
  ]..sort((a, b) => comparePaths(a.path, b.path));
  return PackCheck(missing: missing, mismatched: mismatched, untracked: untracked);
}

/// [p] with also the mods required (even indirectly) by a mod that is on the
/// server: they go from «players only» to both sides. On Modrinth some
/// libraries appear as client only (e.g. athena-ctm, fusion) but the
/// server's mods do not start without them: removing them from the server
/// would break it.
Pack withServerDependencies(Pack p) {
  final byProject = {
    for (final m in p.mods)
      if (m.projectId != null) m.projectId!: m,
  };
  final needed = <String>{};
  final todo = [
    for (final m in p.mods)
      if (m.side.onServer && !m.disabled) ...m.requires,
  ];
  while (todo.isNotEmpty) {
    final id = todo.removeLast();
    if (!needed.add(id)) continue;
    todo.addAll(byProject[id]?.requires ?? const []);
  }
  final fix = [
    for (final m in p.mods)
      if (m.side == PackSide.client && needed.contains(m.projectId))
        m.copyWith(side: PackSide.both),
  ];
  return fix.isEmpty ? p : p.withMods(fix);
}

/// A `manual` entry for an unrecognized jar: hash from the file, side chosen
/// by the admin (by default server only, the safest case: a jar on the
/// server does not break the players' PCs). The file in
/// `client-overrides/mods/` becomes client only. The SHA-512 is required.
PackMod manualEntry(LocalFile f, {PackSide? side, String? name}) {
  final sha512 = f.sha512;
  if (sha512 == null) throw ArgumentError('${f.path}: SHA-512 required');
  var loc = f.path;
  final disabled = loc.toLowerCase().endsWith(disabledSuffix);
  if (disabled) loc = loc.substring(0, loc.length - disabledSuffix.length);
  final inClient = loc.toLowerCase().startsWith('$clientOverridesDir/');
  final path = inClient ? loc.substring(clientOverridesDir.length + 1) : loc;
  final s = side ?? (inClient ? PackSide.client : PackSide.server);
  return PackMod(
    path: path,
    name: name,
    sha1: f.sha1,
    sha512: sha512,
    size: f.size,
    side: s,
    source: PackSource.manual,
    disabled: disabled,
  );
}

// ---------------------------------------------------------------- JSON helper

Map<String, Object?> _obj(Object? v, String what) =>
    v is Map<String, Object?> ? v : throw FormatException('$what: expected an object');

String _str(Map<String, Object?> m, String k) {
  final v = m[k];
  return v is String ? v : throw FormatException('$k: expected a string');
}

String? _optStr(Map<String, Object?> m, String k) {
  final v = m[k];
  if (v == null || v is String) return v as String?;
  throw FormatException('$k: expected a string');
}

int _int(Map<String, Object?> m, String k) {
  final v = m[k];
  return v is int ? v : throw FormatException('$k: expected an integer');
}

int? _optInt(Map<String, Object?> m, String k) {
  final v = m[k];
  if (v == null || v is int) return v as int?;
  throw FormatException('$k: expected an integer');
}

List<String> _strings(Map<String, Object?> m, String k) {
  final v = m[k];
  if (v == null) return const [];
  if (v is! List<Object?>) throw FormatException('$k: expected a list');
  return [for (final s in v) s is String ? s : throw FormatException('$k: expected strings')];
}
