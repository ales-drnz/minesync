// Keeps the lock alive with periodic heartbeats. A 409 or a 404 space_gone
// cancels the operation in progress; network errors and 5xx are transient
// and are retried the next round.
import 'dart:async';

import 'package:ms_protocol/ms_protocol.dart';

import 'hub_client.dart';
import 'sync_errors.dart';

/// Classifies a hub error: is it the loss of the lock?
bool isLockLoss(Object e) =>
    e is ApiError && (e.code == ErrorCode.lockLost || e.code == ErrorCode.locked);

/// Classifies a hub error: was the space deleted?
bool isSpaceGone(Object e) => e is ApiError && e.code == ErrorCode.spaceGone;

final class LockKeeper {
  LockKeeper(this.client, this.space, this.grant, {required this.cancel, LockInfo Function()? info})
    : _info = info ?? (() => const LockInfo());

  final HubClient client;
  final String space;
  final LockGrant grant;

  /// Cancelled with the reason if the lock is lost.
  final CancelToken cancel;
  final LockInfo Function() _info;

  Timer? _timer;
  bool _stopped = false;
  bool _beating = false;

  /// A beat requested while another was in flight: the one in flight carries
  /// the earlier information, so another one starts right away.
  bool _again = false;

  /// Successful beats (for tests and diagnostics).
  int beats = 0;

  void start() {
    _timer ??= Timer.periodic(Duration(milliseconds: grant.heartbeatMs), (_) => _beat());
  }

  Future<void> _beat() async {
    if (_stopped) return;
    if (_beating) {
      _again = true;
      return;
    }
    _beating = true;
    try {
      await client.heartbeat(space, grant.token, _info());
      if (!_stopped) beats++;
    } on Object catch (e) {
      if (_stopped) return;
      if (isSpaceGone(e)) {
        cancel.cancel(SyncException(SyncErrorKind.spaceGone, message: 'space deleted', cause: e));
        stop();
      } else if (isLockLoss(e)) {
        cancel.cancel(SyncException(SyncErrorKind.lockLost, message: 'lock lost', cause: e));
        stop();
      }
      // other errors: transient, retry at the next beat
    } finally {
      _beating = false;
      if (_again && !_stopped) {
        _again = false;
        unawaited(_beat());
      }
    }
  }

  /// A beat right away (the lock's information changed), without waiting for
  /// the next one.
  void beatNow() => unawaited(_beat());

  /// Stops the beats. Idempotent; it is not a loss of the lock.
  void stop() {
    _stopped = true;
    _timer?.cancel();
  }
}
