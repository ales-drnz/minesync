// Java runtimes: search, verification and choice.
//
// Trust model: the server folder is synchronized by the hub, so anyone who
// can push to the space controls its contents. Pressing Play means trusting
// the space members: the script, the mods and any runtime bundled in the
// pack get executed. Before Play MineSync runs NOTHING inside the folder
// (B-SESSION-28): a java in there is reported as found but unverified, with
// the version read from the runtime's `release` file, which is text.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'detect.dart';

/// A Java runtime that was found.
final class JavaRuntime {
  const JavaRuntime({
    required this.path,
    required this.major,
    required this.version,
    this.insideServer = false,
    this.verified = false,
    this.bits = 0,
  });

  /// Path of the java executable.
  final String path;

  /// Major (8, 17, 21…), 0 if unknown.
  final int major;

  /// Full version string, empty if unknown.
  final String version;

  /// Lives inside the server's synchronized folder.
  final bool insideServer;

  /// The version comes from a `java -version` that was really run.
  final bool verified;

  /// 64 or 32 bit, 0 if unknown. A 32-bit JVM cannot handle a large -Xmx.
  final int bits;

  /// Home folder of the runtime (the one above `bin`).
  String get home => p.dirname(p.dirname(path));

  @override
  String toString() =>
      'JavaRuntime($path, $major, "$version"${insideServer ? ', inside' : ''}'
      '${verified ? ', verified' : ''})';
}

/// Maximum wait for a `java -version`: a broken or slow runtime must not
/// block detection.
const Duration javaProbeTimeout = Duration(seconds: 3);

final _versionRe = RegExp(r'version "([^"]+)"');

/// Runs `<path> -version` and extracts the version. Null if it does not
/// start, does not answer within [timeout] or prints no version. It does NOT
/// check where the runtime lives: for those inside the server folder it must
/// be called only after Play.
Future<JavaRuntime?> probeJava(
  String path, {
  Duration timeout = javaProbeTimeout,
  bool insideServer = false,
}) async {
  final Process proc;
  try {
    proc = await Process.start(path, const ['-version'], runInShell: false);
  } on ProcessException {
    return null;
  }
  unawaited(proc.stdin.close().catchError((Object _) {}));
  final out = StringBuffer();
  final done = Future.wait([
    proc.stdout.transform(const Utf8Decoder(allowMalformed: true)).forEach(out.write),
    proc.stderr.transform(const Utf8Decoder(allowMalformed: true)).forEach(out.write),
  ]);
  final int code;
  try {
    code = await proc.exitCode.timeout(timeout);
    await done.timeout(timeout);
  } on TimeoutException {
    proc.kill(ProcessSignal.sigkill);
    return null;
  }
  if (code != 0) return null;
  final txt = out.toString();
  final m = _versionRe.firstMatch(txt);
  if (m == null) return null;
  final v = m.group(1)!;
  final major = javaMajor(v);
  if (major == 0) return null;
  var bits = 0;
  if (txt.contains('64-Bit')) {
    bits = 64;
  } else if (txt.contains('32-Bit') || txt.contains('Client VM')) {
    bits = 32;
  }
  return JavaRuntime(
    path: path,
    major: major,
    version: v,
    insideServer: insideServer,
    verified: true,
    bits: bits,
  );
}

/// [path] is inside [dir] or equal to it, on normalized paths:
/// `dir + "x"` is not inside `dir` (B-SESSION-29).
bool isInside(String path, String dir) {
  if (path.isEmpty || dir.isEmpty) return false;
  final cp = p.canonicalize(path);
  final cd = p.canonicalize(dir);
  return cp == cd || p.isWithin(cd, cp);
}

/// Looks for Java runtimes: those bundled in the pack inside [serverRoot],
/// then JAVA_HOME, PATH and the typical system install folders
/// (Temurin/Adoptium, Zulu, Oracle, Microsoft, Corretto, /usr/lib/jvm,
/// /Library/Java/JavaVirtualMachines, the Minecraft launchers' runtimes…).
///
/// Runs `java -version` ONLY on runtimes outside the server folder
/// (B-SESSION-28). [env] replaces the process environment (tests use it to
/// isolate themselves); with [includeInstallDirs] false only pack, JAVA_HOME
/// and PATH are looked at. Result: pack runtimes first, then by decreasing
/// major.
Future<List<JavaRuntime>> findJavaRuntimes({
  String? serverRoot,
  Map<String, String>? env,
  bool includeInstallDirs = true,
  Duration timeout = javaProbeTimeout,
}) async {
  final environment = env ?? Platform.environment;
  final os = HostOs.current;
  final exe = os == HostOs.windows ? 'java.exe' : 'java';
  final root = serverRoot == null || serverRoot.isEmpty
      ? null
      : p.normalize(p.absolute(serverRoot));

  final cands = <String>[
    if (root != null) ..._bundledJavas(root),
    if (_envValue(environment, 'JAVA_HOME', os) case final jh? when jh.isNotEmpty)
      p.join(jh, 'bin', exe),
    for (final dir in (_envValue(environment, 'PATH', os) ?? '').split(
      os == HostOs.windows ? ';' : ':',
    ))
      if (dir.isNotEmpty) p.join(dir, exe),
    if (includeInstallDirs) ..._installDirJavas(environment, os, exe),
  ];

  // dedupe on the real path: system symlinks (/usr/lib/jvm/default,
  // /etc/alternatives) point to runtimes already in the list
  final seen = <String>{};
  final unique = <({String path, bool inside})>[];
  for (final c in cands) {
    if (!File(c).existsSync()) continue;
    // without execute permission it will not start (happens with runtimes
    // bundled in packs copied from Windows or from zip archives): better not
    // to offer it
    if (os != HostOs.windows && !_executable(c)) continue;
    // on macOS /usr/bin/java is a stub that, without a JDK, opens the
    // "install Java" window: real JDKs are found in their own folders anyway
    if (os == HostOs.macos && c == '/usr/bin/java') continue;
    String real;
    try {
      real = File(c).resolveSymbolicLinksSync();
    } on FileSystemException {
      real = c;
    }
    final key = os == HostOs.windows ? real.toLowerCase() : real;
    if (!seen.add(key)) continue;
    final inside = root != null && (isInside(c, root) || isInside(real, root));
    unique.add((path: c, inside: inside));
  }

  final results = await Future.wait([
    for (final c in unique)
      c.inside ? Future.value(_unverified(c.path)) : probeJava(c.path, timeout: timeout),
  ]);

  final out = <JavaRuntime>[];
  final seenVersion = <String>{};
  for (final j in results) {
    if (j == null) continue;
    if (j.verified && !seenVersion.add('${j.version}/${j.bits}')) continue;
    out.add(j);
  }
  final order = {for (var i = 0; i < out.length; i++) out[i]: i};
  out.sort((a, b) {
    if (a.insideServer != b.insideServer) return a.insideServer ? -1 : 1;
    if (a.major != b.major) return b.major - a.major;
    return order[a]! - order[b]!;
  });
  return out;
}

String? _envValue(Map<String, String> env, String key, HostOs os) {
  if (os != HostOs.windows) return env[key];
  for (final e in env.entries) {
    if (e.key.toUpperCase() == key) return e.value;
  }
  return null;
}

/// Runtime bundled in the pack: never run, version from the `release` file.
JavaRuntime _unverified(String path) {
  final home = p.dirname(p.dirname(path));
  var version = '';
  try {
    final release = File(p.join(home, 'release'));
    if (release.existsSync() && release.lengthSync() < 64 * 1024) {
      final m = RegExp(
        r'^JAVA_VERSION="?([^"\r\n]+)"?',
        multiLine: true,
      ).firstMatch(release.readAsStringSync());
      if (m != null) version = m.group(1)!;
    }
  } on FileSystemException {
    version = '';
  }
  return JavaRuntime(path: path, major: javaMajor(version), version: version, insideServer: true);
}

/// True if [path] has at least one execute bit (POSIX).
bool _executable(String path) {
  try {
    return FileStat.statSync(path).mode & 0x49 != 0; // 0o111
  } on FileSystemException {
    return false;
  }
}

// Many packs bundle a runtime: if the machine has no system Java it is the
// only way to start.
List<String> _bundledJavas(String root) {
  final out = <String>[];
  final dirPatterns = [
    ['runtime*'],
    ['jre*'],
    ['jdk*'],
    ['java*'],
    ['*', 'jre*'],
    ['*', 'jdk*'],
  ];
  final subs = [
    ['bin', 'java'],
    ['bin', 'java.exe'],
    ['Contents', 'Home', 'bin', 'java'],
  ];
  for (final d in dirPatterns) {
    for (final s in subs) {
      out.addAll(_glob(root, [...d, ...s]));
    }
  }
  return out;
}

List<String> _installDirJavas(Map<String, String> env, HostOs os, String exe) {
  final out = <String>[];
  void add(String? base, String rel) {
    if (base == null || base.isEmpty) return;
    out.addAll(_glob(base, rel.split('/')));
  }

  switch (os) {
    case HostOs.windows:
      final roots = [
        for (final k in ['ProgramFiles', 'ProgramFiles(x86)', 'ProgramW6432'])
          _envValue(env, k.toUpperCase(), os),
      ];
      const vendors = [
        'Eclipse Adoptium/*', 'Java/*', 'Microsoft/jdk-*', 'Zulu/*', 'Amazon Corretto/*', //
        'BellSoft/*', 'Eclipse Foundation/*', 'AdoptOpenJDK/*', 'Semeru/*', 'GraalVM/*',
        'SapMachine/*',
      ];
      for (final r in roots) {
        for (final v in vendors) {
          add(r, '$v/bin/$exe');
        }
      }
      final user = _envValue(env, 'USERPROFILE', os);
      final local = _envValue(env, 'LOCALAPPDATA', os);
      final roaming = _envValue(env, 'APPDATA', os);
      add(user, '.jdks/*/bin/$exe');
      // launcher runtimes: on a player's PC the right Java is almost always
      // there, but it is the launcher's, not a system JDK
      for (final r in [local, roaming]) {
        add(r, '.minecraft/runtime/*/windows-x64/*/bin/$exe');
        add(
          r,
          'Packages/Microsoft.4297127D64EC6_8wekyb3d8bbwe/LocalCache/Local/runtime/*/windows-x64/*/bin/$exe',
        );
        add(r, 'PrismLauncher/java/*/bin/$exe');
        add(r, 'ATLauncher/runtimes/*/bin/$exe');
      }
    case HostOs.macos:
      add('/', 'Library/Java/JavaVirtualMachines/*/Contents/Home/bin/java');
      add('/', 'opt/homebrew/opt/openjdk*/bin/java');
      add('/', 'usr/local/opt/openjdk*/bin/java');
      final home = env['HOME'];
      add(home, 'Library/Java/JavaVirtualMachines/*/Contents/Home/bin/java');
      add(
        home,
        'Library/Application Support/minecraft/runtime/*/mac-os*/*/jre.bundle/Contents/Home/bin/java',
      );
      add(home, 'Library/Application Support/PrismLauncher/java/*/bin/java');
      add(home, '.sdkman/candidates/java/*/bin/java');
      add(home, '.jdks/*/bin/java');
    case HostOs.linux:
      add('/', 'usr/lib/jvm/*/bin/java');
      add('/', 'usr/lib/jvm/*/jre/bin/java');
      add('/', 'usr/lib64/jvm/*/bin/java');
      add('/', 'usr/java/*/bin/java');
      add('/', 'opt/java/*/bin/java');
      add('/', 'opt/*/bin/java');
      final home = env['HOME'];
      add(home, '.minecraft/runtime/*/linux/*/bin/java');
      add(home, '.local/share/PrismLauncher/java/*/bin/java');
      add(home, '.var/app/org.prismlauncher.PrismLauncher/data/PrismLauncher/java/*/bin/java');
      add(home, '.local/share/atlauncher/runtimes/*/bin/java');
      add(home, '.sdkman/candidates/java/*/bin/java');
      add(home, '.jdks/*/bin/java');
      add(home, '.gradle/jdks/*/bin/java');
  }
  return out;
}

/// Minimal expansion: `*` inside a segment, no recursion.
List<String> _glob(String base, List<String> segments) {
  var current = [base];
  for (var i = 0; i < segments.length; i++) {
    final seg = segments[i];
    final last = i == segments.length - 1;
    final next = <String>[];
    for (final dir in current) {
      if (!seg.contains('*')) {
        final cand = p.join(dir, seg);
        final type = FileSystemEntity.typeSync(cand);
        if (last
            ? type == FileSystemEntityType.file || type == FileSystemEntityType.link
            : type == FileSystemEntityType.directory || type == FileSystemEntityType.link) {
          next.add(cand);
        }
        continue;
      }
      final re = RegExp('^${seg.split('*').map(RegExp.escape).join('.*')}\$', caseSensitive: false);
      try {
        final names = [
          for (final e in Directory(dir).listSync(followLinks: true))
            if (e is Directory && re.hasMatch(p.basename(e.path))) e.path,
        ]..sort();
        next.addAll(names);
      } on FileSystemException {
        continue;
      }
    }
    current = next;
    if (current.isEmpty) break;
  }
  return current;
}

/// Chooses the runtime for a server that wants major [required] (0 =
/// unknown) (B-SESSION-29): the exact one, otherwise the closest among the
/// newer ones (they usually work), only as a last resort an older one (it
/// fails with UnsupportedClassVersionError at once: the caller should compare
/// the major and warn). A 32-bit runtime is penalized; on a tie the pack's
/// wins, then list order. Null if the list is empty.
JavaRuntime? pickJava(List<JavaRuntime> found, int required) {
  int rank(JavaRuntime j) {
    var r = 0;
    if (required <= 0) {
      r = j.major > 0 ? 100 - j.major.clamp(0, 99) : 200;
      if (j.insideServer) r = 0;
    } else if (j.major == 0) {
      r = 500; // unknown version: better than one certainly too old
    } else if (j.major == required) {
      r = 0;
    } else if (j.major > required) {
      r = 10 + (j.major - required);
    } else {
      r = 1000 + (required - j.major);
    }
    if (j.bits == 32) r += 300;
    return r;
  }

  JavaRuntime? best;
  var bestRank = 0;
  for (final j in found) {
    final r = rank(j);
    if (best == null || r < bestRank || (r == bestRank && j.insideServer && !best.insideServer)) {
      best = j;
      bestRank = r;
    }
  }
  return best;
}
