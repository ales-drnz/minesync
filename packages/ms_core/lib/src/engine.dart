// Engine that synchronises a folder with a hub space.
//
// Pull = checkout of the hub head, never losing local work: changes that
// were never uploaded block the pull (or, if the user chooses to discard
// them, are first copied into .minesync/backup).
// Push = begin → missing blobs → commit, tied to the lock and to the
// generation the local copy starts from (compare-and-swap on the hub).
//
// Pull, push and outbox are extensions of SyncEngine in engine/; this file
// holds what they share.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:ms_protocol/ms_protocol.dart';

import 'atomic.dart';
import 'compress.dart';
import 'disk.dart';
import 'hasher.dart';
import 'hub_client.dart';
import 'local_state.dart';
import 'lock_keeper.dart';
import 'posix.dart';
import 'scanner.dart';
import 'snapshot.dart';
import 'throttle.dart';
import 'sync_errors.dart';
import 'windows_retry.dart';

part 'engine/pull.dart';
part 'engine/push.dart';
part 'engine/outbox.dart';

final _log = Logger('sync');

/// Free-space margin left on the local disk after a pull.
const int localDiskMargin = 256 << 20;

/// Progress of an operation.
final class SyncProgress {
  const SyncProgress(
    this.phase, {
    this.done = 0,
    this.total = 0,
    this.files = 0,
    this.totalFiles = 0,
  });

  /// `scan`, `download`, `upload`, `commit`.
  final String phase;
  final int done;
  final int total;
  final int files;
  final int totalFiles;
}

final class PullResult {
  const PullResult({
    required this.n,
    required this.written,
    required this.deleted,
    required this.backup,
    required this.warnings,
  });

  /// Generation now present locally.
  final int n;
  final int written;
  final int deleted;

  /// Folder with copies of the overwritten local changes, if there are any.
  final String? backup;
  final List<String> warnings;
}

final class PushResult {
  const PushResult({required this.generation, required this.uploaded, required this.kept});

  /// New generation, or null if there was nothing to upload.
  final GenerationSummary? generation;
  final int uploaded;

  /// Files skipped by the scan for which the hub version remains.
  final List<String> kept;
}

final class SyncEngine {
  SyncEngine(
    this.client,
    this.space,
    this.root, {
    HashPool? pool,
    this.parallel = 6,
    this.onProgress,
    this.retries = 3,
    this.retryDelay = const Duration(milliseconds: 500),
    this.uploadLimit = 0,
    this.unreliableMtime = mtimeUnreliable,
  }) : _pool = pool ?? HashPool.shared,
       state = LocalState(root);

  final HubClient client;
  final String space;
  final String root;
  final HashPool _pool;
  final LocalState state;
  final int parallel;
  final int retries;
  final Duration retryDelay;

  /// Bandwidth limit of background uploads (snapshots), in bytes per
  /// second; 0 = no limit. Explicit pushes are not limited: someone is
  /// waiting.
  int uploadLimit;

  /// Which files have a modification time not to be trusted (region files on
  /// Windows); tests change it to exercise that path here too.
  final bool Function(String rel) unreliableMtime;
  final void Function(SyncProgress)? onProgress;

  /// Space exclusions read from the hub at the last successful pull or base
  /// check, or null if not yet read.
  Exclusions? _known;

  /// Threshold of the space's deletion guard («Admin › Protection», with the
  /// space's rule if any): the same as the hub's, so it stops before
  /// uploading anything and with the file list.
  ProtectionSettings _guard = const ProtectionSettings();

  final _tick = Stopwatch()..start();

  /// Byte progress at most every 100 ms (pieces are a few KB: a UI update
  /// per piece would slow the transfer down) and always at the last byte.
  void _byteProgress(SyncProgress p) {
    if (onProgress == null) return;
    if (p.done < p.total && _tick.elapsedMilliseconds < 100) return;
    _tick.reset();
    onProgress!(p);
  }

  String _os(String rel) =>
      Platform.isWindows ? '$root\\${rel.replaceAll('/', r'\')}' : '$root/$rel';

  Future<ScanResult> _scan(Exclusions ex, {bool snapshot = false}) async {
    onProgress?.call(const SyncProgress('scan'));
    try {
      return await scanTree(
        root,
        ex,
        prior: state.loadCache(),
        pool: _pool,
        trustRegionHeaders: snapshot,
        unreliable: unreliableMtime,
      );
    } on ScanException catch (e) {
      throw SyncException(SyncErrorKind.dirSymlink, path: e.path, message: 'directory symlink');
    }
  }

  // --- utilities --------------------------------------------------------------

  static bool _transient(Object e) =>
      e is HubUnreachable ||
      e is TransferStalled ||
      (e is ApiError && e.httpStatus >= 500 && e.code != ErrorCode.diskFull);

  /// Call to the hub with retry on transient errors and translation of API
  /// errors into [SyncException].
  Future<T> _api<T>(Future<T> Function() f, {bool Function(Object)? retryOn}) async {
    try {
      return await _retry(f, retryOn: retryOn ?? _transient);
    } on ApiError catch (e) {
      throw _translate(e);
    }
  }

  Future<T> _retry<T>(Future<T> Function() f, {bool Function(Object)? retryOn}) async {
    final ok = retryOn ?? _transient;
    for (var attempt = 0; ; attempt++) {
      try {
        return await f();
      } catch (e) {
        if (attempt >= retries || !ok(e)) rethrow;
        await Future<void>.delayed(retryDelay * (1 << attempt));
      }
    }
  }

  static Object _translate(ApiError e) => switch (e.code) {
    ErrorCode.staleBase => SyncException(SyncErrorKind.staleBase, message: e.message, cause: e),
    ErrorCode.massDelete => SyncException(SyncErrorKind.massDelete, message: e.message, cause: e),
    ErrorCode.locked ||
    ErrorCode.lockLost => SyncException(SyncErrorKind.lockLost, message: e.message, cause: e),
    ErrorCode.spaceGone => SyncException(SyncErrorKind.spaceGone, message: e.message, cause: e),
    ErrorCode.diskFull => SyncException(SyncErrorKind.hubDiskFull, message: e.message, cause: e),
    ErrorCode.badHash => SyncException(SyncErrorKind.blobRejected, message: e.message, cause: e),
    _ => e,
  };
}

/// Runs [f] on every element with at most [limit] in parallel; at the first
/// error it stops starting others and rethrows it after the ones in
/// progress have finished.
Future<void> _forEachLimited<T>(List<T> items, int limit, Future<void> Function(T) f) async {
  var next = 0;
  Object? error;
  StackTrace? stack;
  Future<void> worker() async {
    while (error == null && next < items.length) {
      final item = items[next++];
      try {
        await f(item);
      } catch (e, s) {
        error ??= e;
        stack ??= s;
      }
    }
  }

  await Future.wait([for (var i = 0; i < math.max(1, limit); i++) worker()]);
  if (error != null) Error.throwWithStackTrace(error!, stack!);
}

final _rng = math.Random.secure();

/// [bytes] random bytes in hexadecimal (pull ids).
String _randomHex(int bytes) =>
    [for (var i = 0; i < bytes; i++) _rng.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
