// Detection of a Minecraft server folder: how it starts, which loader,
// which Minecraft version. It only reads: it executes NOTHING from the
// folder, which is synchronized by the hub and therefore controlled by
// anyone who can push to the space (see java.dart).
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'jar_peek.dart';

/// Operating system for which detection and launch building are done. An
/// explicit parameter because tests must be able to simulate a different host.
enum HostOs {
  linux,
  macos,
  windows;

  static HostOs get current => Platform.isWindows
      ? HostOs.windows
      : Platform.isMacOS
      ? HostOs.macos
      : HostOs.linux;

  /// Extensions of the launch scripts that can run on this system.
  List<String> get scriptExtensions => switch (this) {
    HostOs.linux => const ['.sh'],
    HostOs.macos => const ['.sh', '.command'],
    HostOs.windows => const ['.bat', '.cmd', '.ps1'],
  };
}

/// How a server is started.
sealed class LaunchTarget {
  const LaunchTarget();
}

/// Kind of launch script.
enum ScriptKind { posix, batch, powershell }

/// Launch through the pack's script (run.sh, ServerStart.sh, start.bat…).
final class ScriptLaunch extends LaunchTarget {
  const ScriptLaunch(
    this.path, {
    this.args = const [],
    this.kind = ScriptKind.posix,
    this.executable = false,
    this.bashOnly = false,
    this.crlf = false,
    this.setsHeap = false,
    this.hardcodedJava,
  });

  /// Absolute path of the script.
  final String path;

  /// Arguments to pass to the script.
  final List<String> args;
  final ScriptKind kind;

  /// Has the execute bit (POSIX only): it is launched directly, so the
  /// shebang applies.
  final bool executable;

  /// Uses bash syntax ([[ ]], arrays, pipefail): `sh` (dash) would break it.
  final bool bashOnly;

  /// Windows line endings in a POSIX script: sh/bash will give errors such as
  /// «$'\r': command not found». The UI can warn about it.
  final bool crlf;

  /// The script sets the memory (-Xmx) itself.
  final bool setsHeap;

  /// Hand-written java path in the script (e.g.
  /// `/usr/lib/jvm/java-17/bin/java`), if any: that one will be used instead
  /// of the chosen runtime, because the script is not touched.
  final String? hardcodedJava;
}

/// Direct launch of a jar that can start by itself (`java -jar x.jar nogui`):
/// Fabric/Quilt launcher, vanilla, Paper, Forge up to 1.16.
final class JarLaunch extends LaunchTarget {
  const JarLaunch(this.jarPath, {this.extraArgs = const []});

  /// Absolute path of the jar.
  final String jarPath;

  /// Additional JVM arguments, before `-jar`.
  final List<String> extraArgs;
}

/// Launch through the argument files of Forge/NeoForge 1.17+ (`java
/// @user_jvm_args.txt @libraries/…/unix_args.txt nogui`), when there is no
/// script for this system (pack prepared on another OS).
final class ArgsFileLaunch extends LaunchTarget {
  const ArgsFileLaunch(this.argsFile, {this.jvmArgsFile});

  /// Loader argument file, relative to the working folder, with `/`.
  final String argsFile;

  /// `user_jvm_args.txt` if present, relative to the working folder.
  final String? jvmArgsFile;
}

/// Snapshot of a server folder.
final class ServerLayout {
  const ServerLayout({
    required this.workDir,
    required this.label,
    this.launch,
    this.mcVersion,
    this.loader,
    this.loaderVersion,
    this.declaredJava,
    this.scripts = const [],
    this.empty = false,
  });

  /// Folder to start the server from (may be a subfolder of the linked root,
  /// see B-SESSION-23).
  final String workDir;

  /// How to start it, null if unknown.
  final LaunchTarget? launch;

  /// Minecraft version (e.g. `1.20.1`), best effort.
  final String? mcVersion;

  /// forge | neoforge | fabric | quilt | vanilla, null if unknown.
  final String? loader;

  /// Loader version, best effort.
  final String? loaderVersion;

  /// Java major declared by version.json in the server jar: written by
  /// Mojang, worth more than any table.
  final int? declaredJava;

  /// All the candidate scripts found, in order of preference.
  final List<String> scripts;

  /// Short description of the launch: script or jar name, `?`.
  final String label;

  /// Empty folder: the server has not been downloaded yet (B-SESSION-24).
  final bool empty;

  /// Required Java major: the declared one, otherwise the table.
  int get requiredJavaMajor => declaredJava ?? requiredJava(mcVersion);
}

// Stems of the launch scripts really used in server packs, in order of
// preference. Case-insensitive comparison: on Linux ServerStart.sh,
// StartServer.sh and START.SH all exist.
const _scriptStems = [
  'serverstart', 'server-start', 'server_start', 'startserver', 'start-server', //
  'start_server', 'launchserver', 'launch-server', 'run', 'run_server', 'runserver',
  'start', 'launch', 'server',
];

// Jars that start by themselves with `java -jar`, in order of preference.
final _launcherJars = [
  RegExp(r'^fabric-server-launch\.jar$'),
  RegExp(r'^quilt-server-launch\.jar$'),
  RegExp(r'^forge-.*-universal\.jar$'),
  RegExp(r'^forge-.*\.jar$'),
  RegExp(r'^minecraft_server.*\.jar$'),
  RegExp(r'^server\.jar$'),
  RegExp(r'^paper.*\.jar$'),
  RegExp(r'^purpur.*\.jar$'),
  RegExp(r'^spigot.*\.jar$'),
];

// Traces of the Minecraft version in root jar names: the only one in Forge
// 1.12-1.16 packs, where getting the version wrong means launching with
// Java 21 a server that only exists for Java 8.
final _jarVersion = [
  RegExp(r'fabric-server-mc\.(1\.\d+(?:\.\d+)?)-loader'),
  RegExp(r'^forge-(1\.\d+(?:\.\d+)?)-'),
  RegExp(r'^minecraft_server\.(1\.\d+(?:\.\d+)?)\.jar$'),
  RegExp(r'^server-(1\.\d+(?:\.\d+)?)\.jar$'),
  RegExp(r'^(?:paper|purpur|spigot)[-_](1\.\d+(?:\.\d+)?)'),
];

final _mcVersionRe = RegExp(r'^1\.\d{1,2}(?:\.\d{1,2})?$');

bool _looksLikeMc(String? s) => s != null && _mcVersionRe.hasMatch(s);

/// MineSync's state folders do not count as server content.
bool _isOwnState(String name) => name.startsWith('.minesync');

/// Root contents read only once.
final class _Listing {
  _Listing(this.dir) {
    try {
      for (final e in Directory(dir).listSync(followLinks: false)) {
        final name = p.basename(e.path);
        if (_isOwnState(name)) continue;
        any = true;
        if (e is File || (e is Link && FileSystemEntity.isFileSync(e.path))) files.add(name);
      }
    } on FileSystemException {
      // missing or unreadable folder: empty
    }
    files.sort();
  }

  final String dir;
  final List<String> files = [];
  bool any = false;

  bool has(String name) => files.contains(name);

  /// Jars in the root, installers and sources excluded.
  Iterable<String> get jars => files.where((n) {
    final low = n.toLowerCase();
    return low.endsWith('.jar') && !low.contains('installer') && !low.contains('-sources');
  });
}

/// Snapshots the server folder [root] (B-SESSION-22 … B-SESSION-25).
ServerLayout detectServer(String root, {HostOs? os}) {
  final host = os ?? HostOs.current;
  final dir = _descendToServerRoot(p.normalize(p.absolute(root)), host);
  final ls = _Listing(dir);
  if (!ls.any) return ServerLayout(workDir: dir, label: '?', empty: true);

  final scripts = _findScripts(ls, host);
  final script = _pickScript(scripts);
  final loader = _detectLoader(ls);
  var mc = mcVersionFromLibraries(dir) ?? _versionFromVersionsDir(dir) ?? _versionFromJarNames(ls);
  int? declared;
  final fromJar = _versionFromServerJar(dir);
  if (fromJar != null) {
    // version.json is the authoritative source
    mc = fromJar.id;
    declared = fromJar.java;
  }
  mc ??= _versionFromPackManifest(dir);

  LaunchTarget? launch;
  String label = '?';
  if (script != null) {
    launch = _scriptLaunch(script, host);
    label = p.basename(script);
  } else if (_findArgsFile(dir, host) case final args?) {
    launch = ArgsFileLaunch(
      args,
      jvmArgsFile: ls.has('user_jvm_args.txt') ? 'user_jvm_args.txt' : null,
    );
    label = p.posix.basename(args);
  } else if (_findLauncherJar(ls) case final jar?) {
    launch = JarLaunch(p.join(dir, jar));
    label = jar;
  }

  return ServerLayout(
    workDir: dir,
    launch: launch,
    mcVersion: mc,
    loader: loader,
    loaderVersion: _loaderVersionFromJars(ls) ?? _loaderVersionFromLibraries(dir, loader),
    declaredJava: declared,
    scripts: scripts,
    label: label,
  );
}

// Server pack zips almost always wrap everything in one folder
// ("Modpack-Server/…"): extracted like that, the root has nothing to launch.
// We descend ONE level, only if the subfolder is the only thing present.
String _descendToServerRoot(String dir, HostOs os) {
  if (_isServerRoot(dir, os)) return dir;
  final subs = <String>[];
  try {
    for (final e in Directory(dir).listSync(followLinks: false)) {
      final name = p.basename(e.path);
      if (_isOwnState(name)) continue;
      if (e is Directory) {
        if (!name.startsWith('.')) subs.add(name);
      } else {
        return dir; // there are files in the root: this is the right folder
      }
    }
  } on FileSystemException {
    return dir;
  }
  if (subs.length != 1) return dir; // ambiguous: better not to guess
  final cand = p.join(dir, subs.single);
  return _isServerRoot(cand, os) ? cand : dir;
}

bool _isServerRoot(String dir, HostOs os) {
  for (final marker in ['server.properties', 'eula.txt', 'mods', 'world', 'libraries']) {
    if (FileSystemEntity.typeSync(p.join(dir, marker)) != FileSystemEntityType.notFound) {
      return true;
    }
  }
  final ls = _Listing(dir);
  return _findScripts(ls, os).isNotEmpty || _findLauncherJar(ls) != null;
}

List<String> _findScripts(_Listing ls, HostOs os) {
  final found = <(String, int)>[];
  for (final name in ls.files) {
    final low = name.toLowerCase();
    for (final ext in os.scriptExtensions) {
      if (!low.endsWith(ext)) continue;
      final rank = _scriptStems.indexOf(low.substring(0, low.length - ext.length));
      if (rank >= 0) found.add((p.join(ls.dir, name), rank));
      break;
    }
  }
  found.sort((a, b) => a.$2 != b.$2 ? a.$2 - b.$2 : a.$1.compareTo(b.$1));
  return [for (final f in found) f.$1];
}

// On a tie of order the script that sets the memory wins: packs often ship
// both the installer's run.sh (default heap, 1/4 of RAM: a 400-mod pack
// dies on it) and the author's script with -Xmx.
String? _pickScript(List<String> cands) {
  if (cands.isEmpty) return null;
  for (final c in cands) {
    if (_readSmall(c)?.contains('-Xmx') ?? false) return c;
  }
  return cands.first;
}

String? _readSmall(String path) {
  try {
    final f = File(path);
    if (f.lengthSync() > 512 * 1024) return null;
    return utf8.decode(f.readAsBytesSync(), allowMalformed: true);
  } on FileSystemException {
    return null;
  }
}

final _bashMarkers = ['[[', 'set -o pipefail', '=(', 'pushd', 'function '];
final _quotedJava = RegExp(r'''["']([^"'\n]*[/\\]bin[/\\]javaw?(?:\.exe)?)["']''');
final _bareJava = RegExp(
  r'''(?:^|[\s;&|(=])([^\s"';&|()=]*[/\\]bin[/\\]javaw?(?:\.exe)?)(?=\s|$)''',
);

ScriptLaunch _scriptLaunch(String path, HostOs os) {
  final text = _readSmall(path) ?? '';
  final ext = p.extension(path).toLowerCase();
  final kind = switch (ext) {
    '.bat' || '.cmd' => ScriptKind.batch,
    '.ps1' => ScriptKind.powershell,
    _ => ScriptKind.posix,
  };
  var executable = false;
  if (kind == ScriptKind.posix && os != HostOs.windows) {
    try {
      executable = File(path).statSync().mode & 0x49 != 0; // 0o111
    } on FileSystemException {
      executable = false;
    }
  }
  final firstLine = text.split('\n').first;
  return ScriptLaunch(
    path,
    kind: kind,
    executable: executable,
    bashOnly: firstLine.contains('bash') || _bashMarkers.any(text.contains),
    crlf: kind == ScriptKind.posix && text.contains('\r\n'),
    setsHeap: text.contains('-Xmx'),
    hardcodedJava: _hardcodedJava(text),
  );
}

/// A java written with its path in the script, excluding comment lines and
/// paths built from variables ($JAVA_HOME, %JAVA_HOME%), which instead
/// respect the chosen runtime.
String? _hardcodedJava(String text) {
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    final low = line.toLowerCase();
    if (line.startsWith('#') || line.startsWith('::') || low.startsWith('rem ')) continue;
    for (final m in [..._quotedJava.allMatches(line), ..._bareJava.allMatches(line)]) {
      final path = m.group(1)!;
      if (path.contains(r'$') || path.contains('%')) continue;
      return path;
    }
  }
  return null;
}

// Forge/NeoForge 1.17+ argument files installed in libraries/.
String? _findArgsFile(String dir, HostOs os) {
  final name = os == HostOs.windows ? 'win_args.txt' : 'unix_args.txt';
  for (final base in const [
    ['net', 'neoforged', 'neoforge'],
    ['net', 'neoforged', 'forge'],
    ['net', 'minecraftforge', 'forge'],
  ]) {
    final libs = p.joinAll([dir, 'libraries', ...base]);
    final v = _lastSubdir(libs);
    if (v == null) continue;
    if (File(p.join(libs, v, name)).existsSync()) {
      return ['libraries', ...base, v, name].join('/');
    }
  }
  return null;
}

String? _findLauncherJar(_Listing ls) {
  final jars = ls.jars.toList();
  for (final re in _launcherJars) {
    for (final n in jars) {
      if (re.hasMatch(n.toLowerCase())) return n;
    }
  }
  return null;
}

String? _detectLoader(_Listing ls) {
  final libs = p.join(ls.dir, 'libraries');
  String? loader;
  for (final (sub, name) in const [
    (['net', 'neoforged'], 'neoforge'),
    (['net', 'minecraftforge'], 'forge'),
    (['org', 'quiltmc'], 'quilt'), // Quilt publishes under org.quiltmc
    (['net', 'fabricmc'], 'fabric'),
  ]) {
    if (Directory(p.joinAll([libs, ...sub])).existsSync()) {
      loader = name;
      break;
    }
  }
  // a Quilt server also installs the Fabric libraries: the jar removes the doubt
  if (ls.has('quilt-server-launch.jar')) return 'quilt';
  if (loader == null && ls.has('fabric-server-launch.jar')) return 'fabric';
  if (loader == null) {
    final f = _forgeJar(ls);
    if (f != null) loader = f.neo ? 'neoforge' : 'forge';
  }
  if (loader == null && ls.has('server.properties')) loader = 'vanilla';
  return loader;
}

({String name, bool neo})? _forgeJar(_Listing ls) {
  for (final n in ls.jars) {
    final low = n.toLowerCase();
    if (low.startsWith('neoforge-')) return (name: n, neo: true);
    if (low.startsWith('forge-')) return (name: n, neo: false);
  }
  return null;
}

// forge-<mc>-<loader>[-universal].jar ; neoforge-<loader>.jar
String? _loaderVersionFromJars(_Listing ls) {
  final f = _forgeJar(ls);
  if (f == null) return null;
  final parts = p.withoutExtension(f.name).split('-');
  if (f.neo && parts.length >= 2) return parts[1];
  if (!f.neo && parts.length >= 3) return parts[2];
  return null;
}

/// Fabric or Quilt loader version from the installed libraries
/// (`net/fabricmc/fabric-loader/<ver>`, `org/quiltmc/quilt-loader/<ver>`):
/// Fabric servers have no jar with the version in the name.
String? _loaderVersionFromLibraries(String root, String? loader) {
  final segs = switch (loader) {
    'fabric' => const ['net', 'fabricmc', 'fabric-loader'],
    'quilt' => const ['org', 'quiltmc', 'quilt-loader'],
    _ => null,
  };
  if (segs == null) return null;
  return _lastSubdir(p.joinAll([root, 'libraries', ...segs]));
}

/// Minecraft version from the installed libraries (B-SESSION-25):
/// `net/minecraft/server/<mc>-…`, Forge `forge/<mc>-<ver>`, NeoForge
/// `20.4.x` → `1.20.4`, Fabric `intermediary/<mc>`, Quilt `hashed/<mc>`.
String? mcVersionFromLibraries(String root) {
  String? last(List<String> segs) => _lastSubdir(p.joinAll([root, 'libraries', ...segs]));

  // the vanilla server libraries count for every loader
  final vanilla = last(['net', 'minecraft', 'server'])?.split('-').first;
  if (_looksLikeMc(vanilla)) return vanilla;
  final forge = last(['net', 'minecraftforge', 'forge'])?.split('-').first;
  if (_looksLikeMc(forge)) return forge;
  // NeoForge 1.20.1 lives under net/neoforged/forge as "1.20.1-47.1.x"…
  final neoOld = last(['net', 'neoforged', 'forge'])?.split('-').first;
  if (_looksLikeMc(neoOld)) return neoOld;
  // …from 1.20.2 under net/neoforged/neoforge as "21.1.79" → "1.21.1"
  final neo = last(['net', 'neoforged', 'neoforge']);
  if (neo != null) {
    final parts = neo.split('.');
    final major = int.tryParse(parts.first);
    if (parts.length >= 2 && major != null && major >= 20 && major < 25) {
      final minor = int.tryParse(parts[1]);
      if (minor != null) return minor == 0 ? '1.$major' : '1.$major.$minor';
    }
  }
  for (final segs in const [
    ['net', 'fabricmc', 'intermediary'],
    ['org', 'quiltmc', 'hashed'],
  ]) {
    final v = last(segs);
    if (_looksLikeMc(v)) return v;
  }
  return null;
}

String? _versionFromVersionsDir(String dir) {
  final v = _lastSubdir(p.join(dir, 'versions'));
  return _looksLikeMc(v) ? v : null;
}

String? _versionFromJarNames(_Listing ls) {
  for (final name in ls.jars) {
    final n = name.toLowerCase();
    for (final re in _jarVersion) {
      final m = re.firstMatch(n);
      if (m != null) return m.group(1);
    }
  }
  return null;
}

({String id, int? java})? _versionFromServerJar(String dir) {
  final cands = <String>[];
  final v = _lastSubdir(p.join(dir, 'versions'));
  if (v != null) {
    cands.addAll([
      p.join(dir, 'versions', v, 'server-$v.jar'),
      p.join(dir, 'versions', v, 'server.jar'),
    ]);
  }
  cands.addAll([p.join(dir, 'server.jar'), p.join(dir, 'minecraft_server.jar')]);
  for (final jar in cands) {
    if (!File(jar).existsSync()) continue;
    final bytes = readJarEntry(jar, 'version.json');
    if (bytes == null) continue;
    try {
      final j = jsonDecode(utf8.decode(bytes));
      if (j is! Map<String, Object?>) continue;
      final id = (j['id'] ?? j['name']);
      if (id is! String || id.isEmpty) continue;
      final jv = j['java_version'] ?? (j['javaVersion'] as Map<String, Object?>?)?['majorVersion'];
      return (id: id, java: jv is int && jv > 0 ? jv : null);
    } on Object {
      continue;
    }
  }
  return null;
}

// Manifest of the distributed pack (CurseForge, Modrinth): the only source
// before the first launch, when libraries/ does not exist yet.
String? _versionFromPackManifest(String dir) {
  Object? read(String name) {
    try {
      return jsonDecode(File(p.join(dir, name)).readAsStringSync());
    } on Object {
      return null;
    }
  }

  final cf = read('manifest.json');
  if (cf is Map<String, Object?>) {
    final mc = cf['minecraft'];
    if (mc is Map<String, Object?> &&
        mc['version'] is String &&
        _looksLikeMc(mc['version'] as String)) {
      return mc['version'] as String;
    }
  }
  final mr = read('modrinth.index.json');
  if (mr is Map<String, Object?>) {
    final deps = mr['dependencies'];
    if (deps is Map<String, Object?> &&
        deps['minecraft'] is String &&
        _looksLikeMc(deps['minecraft'] as String)) {
      return deps['minecraft'] as String;
    }
  }
  return null;
}

// The "highest" subfolder in version order: in alphabetical order, on a pack
// updated in place with 1.20.1 and 1.21.1, 1.20.1 won and Java 17 was
// imposed on a 1.21 server.
String? _lastSubdir(String dir) {
  String? best;
  try {
    for (final e in Directory(dir).listSync(followLinks: false)) {
      if (e is! Directory) continue;
      final name = p.basename(e.path);
      if (best == null || compareVersions(name, best) > 0) best = name;
    }
  } on FileSystemException {
    return null;
  }
  return best;
}

/// Compares two version strings number by number.
int compareVersions(String a, String b) {
  final as = _nums(a), bs = _nums(b);
  for (var i = 0; i < as.length || i < bs.length; i++) {
    final x = i < as.length ? as[i] : 0;
    final y = i < bs.length ? bs[i] : 0;
    if (x != y) return x > y ? 1 : -1;
  }
  return a.compareTo(b);
}

final _digits = RegExp(r'\d+');

List<int> _nums(String s) => [for (final m in _digits.allMatches(s)) int.parse(m.group(0)!)];

int _leadingInt(String s) {
  final m = RegExp(r'^\d+').firstMatch(s);
  return m == null ? 0 : int.parse(m.group(0)!);
}

/// Java major required by a Minecraft version (B-SESSION-26):
/// up to 1.16.5 → 8; 1.17 … 1.20.4 → 17 (Mojang asked for 16 for 1.17,
/// but it is out of support and 17 runs it); from 1.20.5 → 21. Unknown or
/// not `1.x` → 0.
int requiredJava(String? mcVersion) {
  if (mcVersion == null) return 0;
  final f = mcVersion.trim().split('.');
  if (f.length < 2) return 0;
  // Year-based numbering (26.1, 26.2…): from 26.1 Java 25 is needed.
  final year = int.tryParse(f[0]);
  if (year != null && year >= 26) return 25;
  if (f[0] != '1') return 0;
  final minor = int.tryParse(f[1]);
  if (minor == null) return 0;
  final patch = f.length >= 3 ? _leadingInt(f[2]) : 0;
  if (minor <= 16) return 8;
  if (minor < 20) return 17;
  if (minor == 20) return patch <= 4 ? 17 : 21;
  return 21;
}

/// Java major of a Java version string (B-SESSION-27): `1.8.0_x` → 8,
/// `17.0.9` → 17, `21.0.1+12` → 21, `24-ea` → 24; not recognizable → 0.
int javaMajor(String versionString) {
  final parts = versionString.trim().split('.');
  if (parts[0] == '1' && parts.length > 1) return _leadingInt(parts[1]);
  return _leadingInt(parts[0]);
}
