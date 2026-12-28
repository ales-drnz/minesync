// What a session shows of itself: phase, saves, uploads, crash, questions and
// signals.

import 'package:flutter/foundation.dart';
import 'package:ms_session/ms_session.dart';

/// Session phase for the interface.
enum SessionPhase {
  /// Lock, pending changes, pull.
  syncing,

  /// Diverging local changes: a choice is needed
  /// ([SessionController.conflict]).
  conflict,
  starting,
  running,
  saving,
  stopping,

  /// Final upload to the hub.
  finalPush,
  ended,
  failed,

  /// Cancelled before starting (conflict cancelled).
  cancelled,
}

/// Save that reached the hub.
@immutable
final class SavedInfo {
  const SavedInfo(this.n, this.at);
  final int n;
  final DateTime at;
}

/// Upload in progress (bytes).
@immutable
/// Progress of a transfer with the hub: the upload of saves or the download
/// of updates before starting.
final class UploadInfo {
  const UploadInfo({
    required this.done,
    required this.total,
    required this.bytesPerSecond,
    this.files = 0,
    this.totalFiles = 0,
  });
  final int done;
  final int total;
  final int bytesPerSecond;

  /// Files completed and to be written (download only).
  final int files;
  final int totalFiles;
  double get fraction => total == 0 ? 0 : (done / total).clamp(0, 1);

  /// Seconds remaining, null if unknown.
  int? get secondsLeft =>
      bytesPerSecond <= 0 ? null : ((total - done) / bytesPerSecond).ceil().clamp(0, 1 << 30);
}

/// How the server was started («Server» panel).
@immutable
final class LaunchInfo {
  const LaunchInfo({
    required this.label,
    this.javaVersion,
    this.xmxMiB,
    this.port,
    this.maxPlayers,
  });
  final String label;
  final String? javaVersion;
  final int? xmxMiB;
  final int? port;
  final int? maxPlayers;
}

/// The server shut down by itself.
@immutable
final class CrashInfo {
  const CrashInfo({
    required this.at,
    required this.restarting,
    required this.attempt,
    required this.maxAttempts,
    required this.lastErrors,
    this.savedN,
  });
  final DateTime at;
  final bool restarting;

  /// Restart attempt in progress (1-based).
  final int attempt;
  final int maxAttempts;

  /// Last error lines of the console.
  final List<String> lastErrors;

  /// Version saved on the hub right after the crash, if known.
  final int? savedN;

  /// Looks like it ran out of memory.
  bool get outOfMemory => lastErrors.any((l) => l.contains('OutOfMemoryError'));
}

/// Notice that does not stop the session (codes of [SessionWarning]).
@immutable
final class SessionNoticeEntry {
  const SessionNoticeEntry(this.at, this.code, {this.paths = const []});
  final DateTime at;
  final String code;
  final List<String> paths;
}

/// Question to the user during startup.
enum SessionPrompt { eula }

/// Choice when facing diverging local changes.
enum ConflictChoice {
  /// The hub's version, with a backup copy of the touched files.
  useHub,

  /// Mine as the new version for everyone (the hub keeps it in history).
  keepMine,
  cancel,
}

/// Event to report (desktop notifications, toasts, dialogs).
sealed class SessionSignal {
  const SessionSignal();
}

final class SignalSaved extends SessionSignal {
  const SignalSaved();
}

final class SignalCrashed extends SessionSignal {
  const SignalCrashed(this.crash);
  final CrashInfo crash;
}

/// Serious alert: `lockLost`, `spaceGone`, `hubDiskFull`.
final class SignalAlert extends SessionSignal {
  const SignalAlert(this.kind);
  final String kind;
}

final class SignalHubLost extends SessionSignal {
  const SignalHubLost();
}

/// The hub is back and received a version.
final class SignalHubBack extends SessionSignal {
  const SignalHubBack();
}

final class SignalEnded extends SessionSignal {
  const SignalEnded({required this.ok});
  final bool ok;
}
