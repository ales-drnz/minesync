// Boundary between the session and the Minecraft server: the process
// (started by the guard in the product, faked in tests) and the recognition
// of console lines. The session depends only on these interfaces.

/// A line of the server console.
final class ServerLine {
  const ServerLine(this.text, {this.stderr = false, required this.at});
  final String text;
  final bool stderr;
  final DateTime at;
}

/// How the server process ended.
final class ServerEnd {
  const ServerEnd({this.exitCode, this.reason = 'exited'});
  final int? exitCode;
  final String reason;
}

/// The running server process.
abstract interface class ServerProcess {
  /// Every line, in order.
  Stream<ServerLine> get lines;

  /// Sends a command on the console.
  Future<void> send(String command);

  /// Clean stop: `stop` on the console, kill after the grace period.
  Future<void> stop();

  /// Immediate kill of the whole process tree.
  Future<void> kill();

  Future<ServerEnd> get exit;
  bool get running;
}

/// Starts the server (once per start and per restart after a crash).
typedef ServerLauncher = Future<ServerProcess> Function();

/// Facts recognised in console lines.
sealed class ServerFact {
  const ServerFact();
}

final class FactStarted extends ServerFact {
  const FactStarted();
}

final class FactJoined extends ServerFact {
  const FactJoined(this.name);
  final String name;
}

final class FactLeft extends ServerFact {
  const FactLeft(this.name);
  final String name;
}

/// "Saved the game": the save requested with `save-all flush` has finished.
final class FactSaved extends ServerFact {
  const FactSaved();
}

final class FactStopping extends ServerFact {
  const FactStopping();
}

/// Recognises the facts of a line; null for everything else (chat included).
typedef LineParser = ServerFact? Function(String line);
