// Local state of a linked folder, in <folder>/.minesync/: the generation
// the local copy starts from (base), the hash cache and the backups of
// overwritten local changes.
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:ms_protocol/ms_protocol.dart';

import 'atomic.dart';
import 'scanner.dart';
import 'snapshot.dart';
import 'windows_retry.dart';

final _log = Logger('sync');

/// Generation the local copy starts from.
final class Base {
  const Base(this.space, this.n, this.digest, this.manifest, {this.pull});

  final String space;
  final int n;
  final String digest;
  final Manifest manifest;

  /// Id of the pull that wrote this base: if it matches that of a leftover
  /// `pull.json`, that pull had finished (see
  /// [LocalState.interruptedPull]).
  final String? pull;

  Map<String, Object?> toJson() => {
    'v': 1,
    'space': space,
    'n': n,
    'digest': digest,
    'pull': ?pull,
    'manifest': manifest.toJson(),
  };
}

/// Pull started and not finished: toward which generation.
final class PullTarget {
  const PullTarget(this.n, this.digest, {this.id});
  final int n;
  final String digest;

  /// Id of the pull, repeated in the base it writes at the end.
  final String? id;
}

/// Commit sent to the hub for which no response arrived: if the hub did it,
/// the generation after [parentN] has the digest [digest] and is ours.
final class Inflight {
  const Inflight(this.pushId, this.parentN, this.parentDigest, this.digest);
  final String pushId;
  final int parentN;
  final String parentDigest;
  final String digest;
}

/// Access to the `.minesync` folder of a local copy.
final class LocalState {
  LocalState(this.root) : dir = '$root${Platform.pathSeparator}.minesync';

  final String root;
  final String dir;

  String get _basePath => '$dir${Platform.pathSeparator}base.json';
  String get _pullPath => '$dir${Platform.pathSeparator}pull.json';
  String get _inflightPath => '$dir${Platform.pathSeparator}inflight.json';
  String get cachePath => '$dir${Platform.pathSeparator}cache.json';
  String get backupDir => '$dir${Platform.pathSeparator}backup';
  String get outboxDir => '$dir${Platform.pathSeparator}outbox';
  String get _pendingPath => '$outboxDir${Platform.pathSeparator}pending.json';

  void _ensureDir() => Directory(dir).createSync(recursive: true);

  /// Saved base, or null if the folder was never synchronised (or the state
  /// is unreadable: then it starts over from scratch, never with invented
  /// data). A base from another space does not count.
  Base? loadBase(String space) {
    try {
      final j = jsonDecode(File(_basePath).readAsStringSync()) as Map<String, Object?>;
      if (j['space'] != space) return null;
      final m = Manifest.fromJson(j['manifest']);
      final digest = j['digest'] as String;
      if (m.digest() != digest) return null; // tampered or truncated state
      return Base(space, j['n'] as int, digest, m, pull: j['pull'] as String?);
    } on Object {
      return null;
    }
  }

  Future<void> saveBase(Base b) async {
    _ensureDir();
    await writeAtomic(_basePath, utf8.encode(jsonEncode(b.toJson())));
  }

  PullTarget? loadPullTarget() {
    try {
      final j = jsonDecode(File(_pullPath).readAsStringSync()) as Map<String, Object?>;
      return PullTarget(j['n'] as int, j['digest'] as String, id: j['id'] as String?);
    } on Object {
      return null;
    }
  }

  Future<void> savePullTarget(PullTarget t) async {
    _ensureDir();
    await writeAtomic(
      _pullPath,
      utf8.encode(jsonEncode({'n': t.n, 'digest': t.digest, 'id': ?t.id})),
    );
  }

  /// Removes `pull.json`. On Windows it retries if Defender or the indexer
  /// hold it open; if it does not succeed it leaves it: the base written by
  /// the pull carries the same id and [interruptedPull] recognises it as done.
  /// After an upload over the hub's head there is no such id: the next pull
  /// then resumes an interrupted one, and backs up what it replaces.
  Future<void> clearPullTarget() async {
    try {
      await retryOnWindowsLock(() => File(_pullPath).delete());
    } on FileSystemException catch (e) {
      _pullTargetLeft(e);
    }
  }

  /// `pull.json` could not be deleted: nothing to say if it was not there.
  void _pullTargetLeft(FileSystemException e) {
    if (FileSystemEntity.typeSync(_pullPath) == FileSystemEntityType.notFound) return;
    _log.warning('pull.json not deleted: $dir', e);
  }

  /// The interrupted pull to resume, or null. A `pull.json` left after a
  /// finished pull (the base has its id: only the deletion was missed) does
  /// not count and is removed. Without this check a leftover file blocked
  /// every save and removed the protection of local changes in the next
  /// session.
  PullTarget? interruptedPull(String space) {
    final t = loadPullTarget();
    if (t == null) return null;
    final b = loadBase(space);
    if (t.id != null && b != null && b.pull == t.id && b.n == t.n && b.digest == t.digest) {
      try {
        retryOnWindowsLockSync(() => File(_pullPath).deleteSync());
      } on FileSystemException catch (e) {
        // it remains: next time it is recognised again
        _pullTargetLeft(e);
      }
      return null;
    }
    return t;
  }

  Inflight? loadInflight() {
    try {
      final j = jsonDecode(File(_inflightPath).readAsStringSync()) as Map<String, Object?>;
      return Inflight(
        j['pushId'] as String,
        j['parentN'] as int,
        j['parentDigest'] as String,
        j['digest'] as String,
      );
    } on Object {
      return null;
    }
  }

  Future<void> saveInflight(Inflight f) async {
    _ensureDir();
    await writeAtomic(
      _inflightPath,
      utf8.encode(
        jsonEncode({
          'pushId': f.pushId,
          'parentN': f.parentN,
          'parentDigest': f.parentDigest,
          'digest': f.digest,
        }),
      ),
    );
  }

  Future<void> clearInflight() async {
    try {
      await File(_inflightPath).delete();
    } on FileSystemException {
      // it was not there
    }
  }

  /// Snapshot awaiting upload, or null.
  Snapshot? loadPending(String space) {
    try {
      final j = jsonDecode(File(_pendingPath).readAsStringSync()) as Map<String, Object?>;
      return Snapshot.fromJson(j, space);
    } on Object {
      return null;
    }
  }

  Future<void> savePending(String space, Snapshot s) async {
    Directory(outboxDir).createSync(recursive: true);
    await writeAtomic(_pendingPath, utf8.encode(jsonEncode(s.toJson(space))));
  }

  /// Removes `pending.json`, retrying on Windows while another process holds
  /// it; if it still cannot go it stays (see [SyncEngine.clearOutbox]).
  Future<void> clearPending() async {
    try {
      await retryOnWindowsLock(() => File(_pendingPath).delete());
    } on FileSystemException {
      // it was not there, or it stayed
    }
  }

  HashCache loadCache() => HashCache.load(cachePath);

  Future<void> saveCache(HashCache c) async {
    _ensureDir();
    await c.save(cachePath);
  }
}
