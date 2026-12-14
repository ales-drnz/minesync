// Server from a modpack published only for players (e.g. a pack that on
// Modrinth has `server_side: unsupported` and no server pack): from the
// `.mrpack` the mods that run on the server are kept and the client-only
// ones are left to the players. Client-only mods stay in the pack with side
// `client` (they go in `client-overrides/mods/`, the server does not load
// them, the players' package contains them). Order of the checks for each
// entry: `env` of the index, side of the project on Modrinth, `environment`
// of `fabric.mod.json`/`quilt.mod.json` for the jars in the overrides;
// whatever is left without information is decided by the admin (by default
// it stays on the server).
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:ms_protocol/ms_protocol.dart' show caseFoldKey, comparePaths;

import 'modrinth.dart';
import 'modrinth_models.dart';
import 'mrpack.dart';
import 'pack.dart';

/// Where an entry ends up.
enum SplitFate {
  /// Installed on the server (and, if `both`, by the players too).
  server,

  /// Players only: excluded from the server.
  clientOnly,

  /// Unknown: the admin decides (by default on the server).
  unknown,
}

/// Where the decision comes from.
enum SplitReason {
  /// `env` of `modrinth.index.json`, or the override folder.
  packIndex,

  /// `client_side`/`server_side` of the project on Modrinth.
  modrinth,

  /// `environment` in the jar's `fabric.mod.json` or `quilt.mod.json`.
  jar,

  /// Resource pack or shader: client-only content.
  clientContent,

  /// No information.
  none,
}

/// A pack entry with its fate.
final class SplitEntry {
  const SplitEntry(this.mod, this.fate, this.reason);
  final PackMod mod;
  final SplitFate fate;
  final SplitReason reason;

  String get name => mod.name ?? mod.file;
  String get key => mod.key;

  @override
  String toString() => '${mod.path}: ${fate.name} (${reason.name})';
}

/// The split of an import between server and players.
final class ServerSplit {
  ServerSplit(this.source, List<SplitEntry> entries)
    : entries = List.unmodifiable(
        entries.toList()..sort((a, b) => comparePaths(a.mod.path, b.mod.path)),
      );

  final MrpackImport source;
  final List<SplitEntry> entries;

  List<SplitEntry> _of(SplitFate f) => [
    for (final e in entries)
      if (e.fate == f) e,
  ];

  List<SplitEntry> get onServer => _of(SplitFate.server);
  List<SplitEntry> get clientOnly => _of(SplitFate.clientOnly);
  List<SplitEntry> get unknown => _of(SplitFate.unknown);

  /// How many entries go on the server leaving out the unknown [excluded].
  int serverCount(Set<String> excluded) =>
      onServer.length + unknown.where((e) => !excluded.contains(e.key)).length;

  /// How many stay for the players only with the unknown [excluded] out.
  int clientCount(Set<String> excluded) =>
      clientOnly.length + unknown.where((e) => excluded.contains(e.key)).length;

  /// The import for the server: client-only entries (and the unknown ones in
  /// [excluded], keys [PackMod.key]) become side `client`; their jars in the
  /// overrides move under `client-overrides/`. Names found on Modrinth stay
  /// in the pack.
  MrpackImport apply({Set<String> excluded = const {}}) {
    final moved = <String>{};
    final mods = <PackMod>[];
    for (final e in entries) {
      final toClient =
          e.fate == SplitFate.clientOnly ||
          (e.fate == SplitFate.unknown && excluded.contains(e.key));
      if (toClient && e.mod.side != PackSide.client) {
        mods.add(e.mod.copyWith(side: PackSide.client));
        moved.add(caseFoldKey(e.mod.path));
      } else {
        mods.add(e.mod);
      }
    }
    final files = [
      for (final f in source.files)
        moved.contains(caseFoldKey(f.path))
            ? PackFileOut('$clientOverridesDir/${f.path}', f.bytes)
            : f,
    ]..sort((a, b) => comparePaths(a.path, b.path));
    return MrpackImport(
      index: source.index,
      pack: source.pack.copyWith(mods: mods),
      files: files,
      warnings: source.warnings,
    );
  }
}

/// `environment` of a Fabric/Quilt jar: `client`, `server`, `*` or null if
/// the jar does not say (or cannot be read).
String? jarEnvironment(List<int> jar) {
  try {
    final zip = ZipDecoder().decodeBytes(jar);
    final fabric = zip.findFile('fabric.mod.json');
    if (fabric != null && fabric.isFile && fabric.size < (1 << 20)) {
      final j = jsonDecode(utf8.decode(fabric.content, allowMalformed: true));
      if (j is Map<String, Object?> && j['environment'] is String) {
        return j['environment']! as String;
      }
    }
    final quilt = zip.findFile('quilt.mod.json');
    if (quilt != null && quilt.isFile && quilt.size < (1 << 20)) {
      final j = jsonDecode(utf8.decode(quilt.content, allowMalformed: true));
      if (j is Map<String, Object?> &&
          j['minecraft'] is Map<String, Object?> &&
          (j['minecraft']! as Map<String, Object?>)['environment'] is String) {
        return (j['minecraft']! as Map<String, Object?>)['environment']! as String;
      }
      final ql = j is Map<String, Object?> ? j['quilt_loader'] : null;
      if (ql is Map<String, Object?> && ql['minecraft'] is Map<String, Object?>) {
        final env = (ql['minecraft']! as Map<String, Object?>)['environment'];
        if (env is String) return env;
      }
    }
  } on Object {
    // not a readable jar
  }
  return null;
}

bool _clientContent(String path) {
  final l = path.toLowerCase();
  return l.startsWith('resourcepacks/') || l.startsWith('shaderpacks/');
}

/// Splits [imp] between server and players without network. [projects]:
/// Modrinth projects by id; [projectBySha1]: project id by the SHA-1 of the
/// files that have no Modrinth URL (recognized by hash).
ServerSplit splitForServer(
  MrpackImport imp, {
  Map<String, MrProject> projects = const {},
  Map<String, String> projectBySha1 = const {},
}) {
  final withEnv = {
    for (final f in imp.index.files)
      if (f.env != null) caseFoldKey(f.path),
  };
  final bytes = {for (final f in imp.files) caseFoldKey(f.path): f.bytes};
  final out = <SplitEntry>[];
  for (final m0 in imp.pack.mods) {
    final pid = m0.projectId ?? projectBySha1[m0.sha1];
    final pr = pid == null ? null : projects[pid];
    final m = pr != null && m0.name == null && pr.title.isNotEmpty
        ? m0.copyWith(name: pr.title)
        : m0;
    SplitEntry e(SplitFate f, SplitReason r) => SplitEntry(m, f, r);
    if (m.side == PackSide.client) {
      out.add(e(SplitFate.clientOnly, SplitReason.packIndex));
      continue;
    }
    if (m.side == PackSide.server) {
      out.add(e(SplitFate.server, SplitReason.packIndex));
      continue;
    }
    if (pr != null && pr.serverSide == MrEnv.unsupported) {
      out.add(e(SplitFate.clientOnly, SplitReason.modrinth));
      continue;
    }
    final jar = bytes[caseFoldKey(m.location)];
    final jarEnv = jar == null ? null : jarEnvironment(jar);
    if (jarEnv == 'client') {
      out.add(e(SplitFate.clientOnly, SplitReason.jar));
      continue;
    }
    if (withEnv.contains(caseFoldKey(m.path))) {
      out.add(e(SplitFate.server, SplitReason.packIndex));
      continue;
    }
    if (pr != null && pr.serverSide.supported) {
      out.add(e(SplitFate.server, SplitReason.modrinth));
      continue;
    }
    if (jarEnv == 'server' || jarEnv == '*') {
      out.add(e(SplitFate.server, SplitReason.jar));
      continue;
    }
    if (_clientContent(m.path)) {
      out.add(e(SplitFate.clientOnly, SplitReason.clientContent));
      continue;
    }
    out.add(e(SplitFate.unknown, SplitReason.none));
  }
  return ServerSplit(imp, out);
}

/// Like [splitForServer], asking Modrinth for the entries' projects (by id
/// from the CDN URLs, the other files by SHA-1). If Modrinth does not
/// respond the split is made with what the `.mrpack` says.
Future<ServerSplit> resolveServerSplit(MrpackImport imp, ModrinthClient modrinth) async {
  final ids = <String>{for (final m in imp.pack.mods) ?m.projectId};
  final bySha = <String, String>{};
  final projects = <String, MrProject>{};
  try {
    final unknownHashes = [
      for (final m in imp.pack.mods)
        if (m.projectId == null) m.sha1,
    ];
    if (unknownHashes.isNotEmpty) {
      final found = await modrinth.versionFiles(unknownHashes);
      for (final e in found.entries) {
        bySha[e.key] = e.value.projectId;
        ids.add(e.value.projectId);
      }
    }
    final l = ids.toList()..sort();
    for (var i = 0; i < l.length; i += 100) {
      final chunk = l.sublist(i, i + 100 > l.length ? l.length : i + 100);
      for (final p in await modrinth.projects(chunk)) {
        projects[p.id] = p;
      }
    }
  } on ModrinthUnavailable {
    // without Modrinth: go with the index and the jars
  } on ModrinthException {
    // odd response: same
  }
  return splitForServer(imp, projects: projects, projectBySha1: bySha);
}
