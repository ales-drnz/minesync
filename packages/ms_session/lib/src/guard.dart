// Link to the guard: the Minecraft server runs under the guard process,
// which stops it cleanly even if the app dies.
import 'dart:io';

import 'package:minesync_guard/minesync_guard.dart';
import 'package:ms_minecraft/ms_minecraft.dart';

import 'server_process.dart';

export 'package:minesync_guard/minesync_guard.dart'
    show EarlierServer, GuardPidFile, settleEarlierServer;

/// Where the guard records a running server of the folder [root] (inside
/// MineSync's state folder, never synced).
String guardPidFile(String root) =>
    '$root${Platform.pathSeparator}.minesync${Platform.pathSeparator}guard.pid';

/// Server process started through the guard.
final class GuardServerProcess implements ServerProcess {
  GuardServerProcess._(this._g);

  /// Starts [launch] under the guard. [guard] is the guard command (the
  /// compiled binary, or `dart run .../minesync_guard.dart` in development).
  /// After a stop the server is killed only after [grace] of console
  /// silence, or after [graceMax] even if it is still writing. With
  /// [pidFile] the guard records the running tree there ([guardPidFile]).
  static Future<GuardServerProcess> start(
    List<String> guard,
    LaunchCommand launch, {
    Duration grace = const Duration(seconds: 60),
    Duration graceMax = const Duration(minutes: 10),
    String? logPath,
    String? pidFile,
  }) async => GuardServerProcess._(
    await GuardClient.start(
      guard: guard,
      executable: launch.executable,
      args: launch.args,
      workDir: launch.workDir,
      env: launch.env,
      grace: grace,
      graceMax: graceMax,
      logPath: logPath,
      pidFile: pidFile,
    ),
  );

  final GuardClient _g;

  @override
  late final Stream<ServerLine> lines = _g.lines.map(
    (l) => ServerLine(truncateConsoleLine(l.text), stderr: l.stderr, at: l.at),
  );

  @override
  Future<void> send(String command) => _g.send(command);

  @override
  Future<void> stop() => _g.stop();

  @override
  Future<void> kill() => _g.kill();

  @override
  Future<ServerEnd> get exit async {
    final e = await _g.exit;
    return ServerEnd(exitCode: e.exitCode, reason: e.reason);
  }

  @override
  bool get running => _g.running;

  /// "Clean" exit requested by us or by the server itself (not a crash).
  static bool isClean(ServerEnd e) =>
      e.reason == GuardExit.stopped || (e.reason == GuardExit.exited && e.exitCode == 0);
}
