// Why a session does not start.

/// The session could not be started for an app reason (not a sync one).
sealed class SessionStartError implements Exception {
  const SessionStartError();
}

/// The required Java version is missing.
final class JavaMissing extends SessionStartError {
  const JavaMissing(this.required);
  final int required;
}

/// No way to start the server was found (neither script nor jar).
final class NoLaunchFound extends SessionStartError {
  const NoLaunchFound();
}

/// The user did not accept the Minecraft EULA.
final class EulaDeclined extends SessionStartError {
  const EulaDeclined();
}

/// The guard is not installed next to the app.
final class GuardMissing extends SessionStartError {
  const GuardMissing();
}

/// A server started earlier in this folder is still running: another
/// session (for example from the command line) is playing, or the guard of
/// a session whose app died is still stopping it.
final class ServerStillRunning extends SessionStartError {
  const ServerStillRunning();
}
