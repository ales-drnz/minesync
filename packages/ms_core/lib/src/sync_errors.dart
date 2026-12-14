// Sync engine errors: each has a kind that the interfaces translate, and the
// data needed to explain it to the user.
import 'dart:async';

/// Kind of sync error.
enum SyncErrorKind {
  /// There are local changes never uploaded: the pull would overwrite them.
  dirtyLocal,

  /// The local copy does not start from the hub head: a pull is needed first.
  staleBase,

  /// The push would delete too many files (or all, from an empty folder).
  massDelete,

  /// The hub is empty and the local folder is not: upload, do not download.
  emptyRemote,

  /// The lock is no longer ours.
  lockLost,

  /// The space was deleted on the hub.
  spaceGone,

  /// The received manifest contains invalid paths or hashes.
  badManifest,

  /// A downloaded blob does not match its hash.
  corruptDownload,

  /// The hub rejected an uploaded blob (the file changed during the push).
  blobRejected,

  /// Not enough space on the local disk.
  localDiskFull,

  /// Not enough space on the hub.
  hubDiskFull,

  /// A link to a folder cannot be synchronised.
  dirSymlink,

  /// Not enough space for the snapshot's outbox.
  outboxNoSpace,

  /// The snapshot no longer matches the files (changed during the copy, or
  /// a requested blob is no longer as it was).
  snapshotStale,

  /// Operation cancelled by whoever asked for it.
  cancelled,
}

/// Sync error.
final class SyncException implements Exception {
  const SyncException(
    this.kind, {
    this.message = '',
    this.diverged = false,
    this.changed = const [],
    this.removed = const [],
    this.base,
    this.head,
    this.path,
    this.cause,
  });

  final SyncErrorKind kind;
  final String message;

  /// For [SyncErrorKind.dirtyLocal]: someone else uploaded after our base
  /// (a choice is needed), otherwise it is enough to upload before downloading.
  final bool diverged;
  final List<String> changed;
  final List<String> removed;
  final int? base;
  final int? head;
  final String? path;
  final Object? cause;

  @override
  String toString() => 'SyncException(${kind.name}): $message';
}

/// Cooperative cancellation signal.
final class CancelToken {
  bool _cancelled = false;
  SyncException? _reason;
  final _listeners = <void Function()>[];
  Completer<Object>? _done;

  /// Completes with the reason when the operation is cancelled.
  Future<Object> get whenCancelled {
    final c = _done ??= Completer<Object>();
    if (_cancelled && !c.isCompleted) {
      c.complete(_reason ?? const SyncException(SyncErrorKind.cancelled));
    }
    return c.future;
  }

  bool get isCancelled => _cancelled;

  /// Reason, if the cancellation comes from an error (e.g. lost lock).
  SyncException? get reason => _reason;

  void cancel([SyncException? reason]) {
    if (_cancelled) return;
    _cancelled = true;
    _reason = reason;
    final d = _done;
    if (d != null && !d.isCompleted) {
      d.complete(reason ?? const SyncException(SyncErrorKind.cancelled));
    }
    for (final l in List.of(_listeners)) {
      l();
    }
  }

  void onCancel(void Function() f) => _cancelled ? f() : _listeners.add(f);

  /// Throws if cancelled.
  void check() {
    if (_cancelled) throw _reason ?? const SyncException(SyncErrorKind.cancelled);
  }
}
