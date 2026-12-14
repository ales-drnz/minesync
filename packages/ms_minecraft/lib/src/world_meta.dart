// World metadata derived from files and paths, without reading the disk:
// server.properties → ServerProperties, WorldChip summary from the paths
// present, name of the world folder. Used by the hub (which works on
// manifests) and the desktop app.
import 'package:ms_protocol/ms_protocol.dart';

import 'detect.dart' show compareVersions;

/// World folder: `level-name` of server.properties, `world` if missing.
/// A value that is not a simple relative path becomes `world`.
String levelFolder(Map<String, String> props) {
  final v = props['level-name']?.trim() ?? '';
  if (v.isEmpty ||
      v.startsWith('/') ||
      v.contains('\\') ||
      v.split('/').any((s) => s.isEmpty || s == '.' || s == '..')) {
    return 'world';
  }
  return v;
}

final _formatting = RegExp('§.?', dotAll: true);

/// Strips Minecraft's `§x` formatting codes.
String stripFormatting(String s) => s.replaceAll(_formatting, '');

/// The subset of server.properties that the hub shows. Missing or invalid
/// keys stay null.
ServerProperties serverPropertiesInfo(Map<String, String> props, {int? whitelistCount}) {
  int? i(String k) => int.tryParse(props[k]?.trim() ?? '');
  bool? b(String k) => switch (props[k]?.trim().toLowerCase()) {
    'true' => true,
    'false' => false,
    _ => null,
  };
  final port = i('server-port');
  final motd = props['motd'];
  return ServerProperties(
    motd: motd == null ? null : stripFormatting(motd),
    maxPlayers: i('max-players'),
    pvp: b('pvp'),
    whitelist: b('white-list'),
    whitelistCount: whitelistCount,
    viewDistance: i('view-distance'),
    simulationDistance: i('simulation-distance'),
    port: port != null && port > 0 && port < 65536 ? port : null,
    onlineMode: b('online-mode'),
  );
}

/// Server summary from file paths (using `/`): loader and its version from
/// the libraries, Minecraft version from [mcVersion] (normally `Version.Name`
/// of level.dat) or from the vanilla libraries, mods = jars in `mods/`.
/// [levelDir] is the world folder.
WorldChip chipFromPaths(Iterable<String> paths, {String? mcVersion, String levelDir = 'world'}) {
  final top = <String>{};
  final libs = <String, Set<String>>{}; // group/artifact → versions
  var mods = 0;
  var level = false;
  for (final path in paths) {
    final segs = path.split('/');
    if (segs.length == 1) top.add(path.toLowerCase());
    if (segs.length == 2 && segs[0] == 'mods' && segs[1].toLowerCase().endsWith('.jar')) mods++;
    if (segs[0] == '.fabric') top.add('.fabric/');
    if (path == '$levelDir/level.dat') level = true;
    if (segs.length >= 5 && segs[0] == 'libraries') {
      // libraries/<group…>/<artifact>/<version>/<file>
      final key = segs.sublist(1, segs.length - 2).join('/');
      (libs[key] ??= {}).add(segs[segs.length - 2]);
    }
  }
  bool hasLib(String prefix) => libs.keys.any((k) => k == prefix || k.startsWith('$prefix/'));
  String? newest(String artifact) {
    final vs = libs[artifact];
    if (vs == null || vs.isEmpty) return null;
    return vs.reduce((a, b) => compareVersions(a, b) >= 0 ? a : b);
  }

  String? afterDash(String? v) {
    if (v == null) return null;
    final i = v.indexOf('-');
    return i < 0 ? v : v.substring(i + 1);
  }

  Loader? loader;
  String? loaderVersion;
  // Quilt also installs the Fabric libraries: its launch jar comes first
  if (top.contains('quilt-server-launch.jar') || hasLib('org/quiltmc')) {
    loader = Loader.quilt;
    loaderVersion = newest('org/quiltmc/quilt-loader');
  } else if (top.contains('fabric-server-launch.jar') ||
      top.contains('.fabric/') ||
      hasLib('net/fabricmc/fabric-loader')) {
    loader = Loader.fabric;
    loaderVersion = newest('net/fabricmc/fabric-loader');
  } else if (hasLib('net/neoforged')) {
    loader = Loader.neoforge;
    // since 1.20.2 net/neoforged/neoforge/<ver>; 1.20.1 net/neoforged/forge/<mc>-<ver>
    loaderVersion = newest('net/neoforged/neoforge') ?? afterDash(newest('net/neoforged/forge'));
  } else if (hasLib('net/minecraftforge')) {
    loader = Loader.forge;
    loaderVersion = afterDash(newest('net/minecraftforge/forge'));
  } else {
    final paper = top.where((n) => n.startsWith('paper') && n.endsWith('.jar')).toList()..sort();
    if (paper.isNotEmpty) {
      loader = Loader.paper;
      // paper-<mc>-<build>.jar
      final parts = paper.last.substring(0, paper.last.length - 4).split('-');
      if (parts.length >= 3) loaderVersion = parts.last;
    } else if (level || top.contains('server.jar')) {
      loader = Loader.vanilla;
    }
  }
  var mc = mcVersion;
  if (mc == null || mc.isEmpty) {
    final v = newest('net/minecraft/server');
    mc = v?.split('-').first;
  }
  return WorldChip(mcVersion: mc, loader: loader, loaderVersion: loaderVersion, mods: mods);
}
