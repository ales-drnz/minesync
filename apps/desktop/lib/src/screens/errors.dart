// User-facing texts of the errors.
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';

import '../l10n/l10n.dart';

/// User-facing text of a sync or hub error.
String errorText(AppStrings s, Object e) {
  final c = s.sync;
  String cap(String t) => t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
  if (e is SyncException) {
    return cap(switch (e.kind) {
      SyncErrorKind.dirtyLocal => s.server.dirtyText(
        diverged: e.diverged,
        changed: e.changed.length,
        removed: e.removed.length,
      ),
      SyncErrorKind.staleBase => c.errStaleBase,
      SyncErrorKind.massDelete => c.errMassDelete(e.removed.length),
      SyncErrorKind.emptyRemote => c.errEmptyRemote,
      SyncErrorKind.lockLost => c.errLockLost,
      SyncErrorKind.spaceGone => c.errSpaceGone,
      SyncErrorKind.badManifest => c.errBadManifest,
      SyncErrorKind.corruptDownload => c.errCorruptDownload,
      SyncErrorKind.blobRejected => c.errBlobRejected,
      SyncErrorKind.localDiskFull => c.errLocalDiskFull,
      SyncErrorKind.hubDiskFull => c.errHubDiskFull,
      SyncErrorKind.dirSymlink => c.errDirSymlink(e.path ?? ''),
      SyncErrorKind.outboxNoSpace => c.errOutboxNoSpace,
      SyncErrorKind.snapshotStale => c.errSnapshotStale,
      SyncErrorKind.cancelled => c.errCancelled,
    });
  }
  if (e is HubUnreachable) return s.errors.offline;
  if (e is TransferStalled) return cap(c.errStalled);
  if (e is ApiError) return s.errors.api(e.code, e.details);
  return '$e';
}
