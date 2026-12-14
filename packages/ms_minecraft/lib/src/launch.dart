// From the detected layout to the command to run. Pure: it starts nothing,
// process supervision lives elsewhere.
import 'dart:io';

import 'package:path/path.dart' as p;

import 'detect.dart';
import 'java.dart';

/// Launch command of the server.
final class LaunchCommand {
  const LaunchCommand({
    required this.executable,
    required this.args,
    required this.workDir,
    this.env = const {},
  });

  final String executable;
  final List<String> args;
  final String workDir;

  /// Variables to set ON TOP of the inherited environment (PATH already
  /// complete).
  final Map<String, String> env;

  @override
  String toString() => 'LaunchCommand($executable ${args.join(' ')} in $workDir)';
}

/// The layout has no way to start the server.
final class NoLaunchTarget implements Exception {
  const NoLaunchTarget(this.workDir);

  final String workDir;

  @override
  String toString() => 'NoLaunchTarget: no start script or launchable jar in $workDir';
}

/// Builds the launch command for [l].
///
/// With a script the chosen runtime is imposed through the environment,
/// without touching the script: JAVA_HOME, JAVA and its `bin` at the head of
/// PATH (Forge/Fabric scripts call a bare `java`). A script that hardcodes
/// the java path ([ScriptLaunch.hardcodedJava]) is respected, and so is the
/// memory it sets: [xmxMiB] only applies to jars and argument files.
/// [baseEnv] is the inherited environment (the process one by default), used
/// to compose the PATH.
LaunchCommand buildLaunch(
  ServerLayout l, {
  JavaRuntime? java,
  int? xmxMiB,
  HostOs? os,
  Map<String, String>? baseEnv,
}) {
  final host = os ?? HostOs.current;
  final target = l.launch;
  if (target == null) throw NoLaunchTarget(l.workDir);
  final env = java == null
      ? const <String, String>{}
      : _javaEnv(java, host, baseEnv ?? Platform.environment);
  final javaExe = java?.path ?? 'java';
  final xmx = xmxMiB != null && xmxMiB > 0 ? ['-Xmx${xmxMiB}M'] : const <String>[];

  switch (target) {
    case ScriptLaunch(:final path, :final kind, :final args):
      final base = p.basename(path);
      return switch (kind) {
        // `call` handles names with spaces and .bat files that call others
        ScriptKind.batch => LaunchCommand(
          executable: 'cmd.exe',
          args: ['/c', 'call', base, ...args],
          workDir: l.workDir,
          env: env,
        ),
        ScriptKind.powershell => LaunchCommand(
          executable: 'powershell.exe',
          args: ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', base, ...args],
          workDir: l.workDir,
          env: env,
        ),
        // executable: launch it directly so the shebang applies; handing it
        // to sh (dash) would break half the world's bash modpack scripts
        ScriptKind.posix when target.executable && !target.crlf => LaunchCommand(
          executable: path,
          args: args,
          workDir: l.workDir,
          env: env,
        ),
        ScriptKind.posix => LaunchCommand(
          executable: target.bashOnly ? 'bash' : 'sh',
          args: [base, ...args],
          workDir: l.workDir,
          env: env,
        ),
      };
    case JarLaunch(:final jarPath, :final extraArgs):
      return LaunchCommand(
        executable: javaExe,
        args: [
          ...xmx,
          ...extraArgs,
          '-jar',
          p.relative(jarPath, from: l.workDir),
          'nogui',
        ],
        workDir: l.workDir,
        env: env,
      );
    case ArgsFileLaunch(:final argsFile, :final jvmArgsFile):
      return LaunchCommand(
        executable: javaExe,
        args: [
          if (jvmArgsFile != null) '@$jvmArgsFile',
          // after user_jvm_args.txt: the JVM honours the last -Xmx
          ...xmx,
          '@$argsFile',
          'nogui',
        ],
        workDir: l.workDir,
        env: env,
      );
  }
}

Map<String, String> _javaEnv(JavaRuntime java, HostOs os, Map<String, String> base) {
  final ctx = os == HostOs.windows ? p.windows : p.posix;
  final bin = ctx.dirname(java.path);
  var pathKey = 'PATH';
  if (os == HostOs.windows) {
    // on Windows the key is usually "Path"
    for (final k in base.keys) {
      if (k.toUpperCase() == 'PATH') {
        pathKey = k;
        break;
      }
    }
  }
  final old = base[pathKey];
  final sep = os == HostOs.windows ? ';' : ':';
  return {
    'JAVA_HOME': ctx.dirname(bin),
    'JAVA': java.path,
    pathKey: old == null || old.isEmpty ? bin : '$bin$sep$old',
  };
}
