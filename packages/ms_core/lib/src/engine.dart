// Engine that synchronises a folder with a hub space.
//
// Pull = checkout of the hub head, never losing local work: changes that
// were never uploaded block the pull (or, if the user chooses to discard
// them, are first copied into .minesync/backup).
// Push = begin → missing blobs → commit, tied to the lock and to the
// generation the local copy starts from (compare-and-swap on the hub).
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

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

  // --- pull -------------------------------------------------------------------

  /// Brings the folder to the hub head.
  Future<PullResult> pull({bool discardLocal = false, CancelToken? cancel}) async =>
      (await _pull(discardLocal: discardLocal, cancel: cancel))!;

  /// The pull check without downloading or touching files: throws the same
  /// `dirtyLocal` [SyncException] that [pull] would (local changes not to be
  /// lost). It does not need the lock: the session uses it before taking it,
  /// so a conflict does not leave a game that never started in the History.
  Future<void> checkPull() => _pull(checkOnly: true);

  Future<PullResult?> _pull({
    bool discardLocal = false,
    CancelToken? cancel,
    bool checkOnly = false,
  }) async {
    final ct = cancel ?? CancelToken();
    await _adoptInflight();
    final details = await _api(() => client.space(space));
    final headSummary = details.summary.head;
    final Manifest remote;
    final int remoteN;
    final String remoteDigest;
    if (headSummary == null) {
      remote = Manifest.empty;
      remoteN = 0;
      remoteDigest = emptyDigest;
    } else {
      final Generation g;
      try {
        g = await _retry(() => client.generation(space, n: headSummary.n));
      } on FormatException catch (e) {
        throw SyncException(SyncErrorKind.badManifest, message: '$e', cause: e);
      } on ManifestError catch (e) {
        throw SyncException(SyncErrorKind.badManifest, message: '$e', path: e.path, cause: e);
      }
      if (g.manifest.digest() != g.digest) {
        throw const SyncException(SyncErrorKind.badManifest, message: 'digest mismatch');
      }
      remote = g.manifest;
      remoteN = g.n;
      remoteDigest = g.digest;
    }
    ct.check();

    Directory(root).createSync(recursive: true);
    final ex = _known = Exclusions(details.exclusions);
    _guard = details.settings?.protection ?? const ProtectionSettings();
    final base = state.loadBase(space);
    final interrupted = state.interruptedPull(space) != null;
    final scan = await _scan(ex);
    final local = scan.manifest;
    ct.check();

    // Work at risk: local files different from both the base and the hub.
    final atRisk = <String>[];
    for (final e in local.files.entries) {
      final r = remote[e.key];
      if (r != null && r.sameContent(e.value)) continue;
      final b = base?.manifest[e.key];
      if (b != null && b.sameContent(e.value)) continue;
      atRisk.add(e.key);
    }
    // Files skipped by the scan (unreadable, unstable, case duplicates) but
    // present on disk: the content is unknown. If the hub did not change
    // them with respect to the base they stay as they are; otherwise they
    // are at risk like a local change (with "discard local" always).
    final blind = <String>{};
    final untouched = <String>{};
    for (final p in scan.skipped) {
      final r = remote[p];
      if (r == null || FileSystemEntity.typeSync(_os(p)) != FileSystemEntityType.file) continue;
      final b = base?.manifest[p];
      if (!discardLocal && b != null && b.sameContent(r)) {
        untouched.add(p);
      } else if (blind.add(p)) {
        atRisk.add(p);
      }
    }
    final removedLocally = [
      for (final p in base?.manifest.files.keys ?? const <String>[])
        if (local[p] == null && !scan.skipped.contains(p)) p,
    ];

    if (remoteN == 0 && !local.isEmpty) {
      if (discardLocal) {
        throw const SyncException(SyncErrorKind.emptyRemote, message: 'hub is empty, push instead');
      }
      throw SyncException(
        SyncErrorKind.dirtyLocal,
        changed: local.files.keys.toList(),
        base: base?.n,
        head: 0,
        message: 'local files, empty hub',
      );
    }

    String? backup;
    final warnings = <String>[];
    if (atRisk.isNotEmpty) {
      if (!discardLocal && !interrupted) {
        final diverged = base == null || base.n != remoteN || base.digest != remoteDigest;
        throw SyncException(
          SyncErrorKind.dirtyLocal,
          diverged: diverged,
          changed: atRisk,
          removed: removedLocally,
          base: base?.n,
          head: remoteN,
          message: 'unpushed local changes',
        );
      }
      if (!checkOnly) {
        final (dir, failed) = await _backup(atRisk, blind);
        backup = dir;
        // without a copy nothing is overwritten: the local file stays
        for (final p in failed) {
          untouched.add(p);
          warnings.add('unreadable kept: $p');
        }
      }
    }
    if (checkOnly) return null;

    // Plan: deletions, writes, permissions only.
    final skipped = scan.skipped.toSet();
    final toDelete = [
      for (final p in local.files.keys)
        if (remote[p] == null) p,
    ];
    final toWrite = <String>[];
    final chmodOnly = <String>[];
    for (final e in remote.files.entries) {
      if (skipped.contains(e.key)) {
        // unreadable or locked locally: it is written (after the backup),
        // unless it must be left as it is
        if (!untouched.contains(e.key)) toWrite.add(e.key);
        continue;
      }
      final l = local[e.key];
      if (l == null) {
        toWrite.add(e.key);
      } else if (l.h != e.value.h || l.size != e.value.size) {
        toWrite.add(e.key);
      } else if (l.x != e.value.x) {
        chmodOnly.add(e.key);
      }
    }
    final need = toWrite.fold<int>(0, (a, p) => a + remote[p]!.size);
    if (need > 0) {
      final free = diskSpace(root).free;
      if (free < need + localDiskMargin) {
        throw SyncException(SyncErrorKind.localDiskFull, message: 'need $need bytes, free $free');
      }
    }

    final pullId = _randomHex(8);
    await state.savePullTarget(PullTarget(remoteN, remoteDigest, id: pullId));

    // temporary files left by interrupted writes (kill, power off)
    for (final p in scan.parts) {
      try {
        File(p).deleteSync();
      } on FileSystemException {
        // already gone
      }
    }

    // Before the writes only the files that free a name to write are
    // deleted (even one that changes only by case on case-insensitive file
    // systems, or a file in place of a folder). The others are deleted
    // later: their pieces are still needed as local sources (a moved file
    // or a renamed folder are not downloaded again).
    final names = <String>{};
    for (final p in toWrite) {
      final k = caseFoldKey(p);
      names.add(k);
      for (var i = k.indexOf('/'); i >= 0; i = k.indexOf('/', i + 1)) {
        names.add(k.substring(0, i));
      }
    }
    // A deletion that fails must not be forgotten: the base saved below says
    // the file is gone, so the next push would find it as a new local file
    // and upload it again for everyone. It is retried while another process
    // holds it (Windows); if it is still there the pull fails after the
    // writes, without saving the base, and `pull.json` keeps it interrupted:
    // pushes are refused and the next pull resumes and deletes it.
    FileSystemException? undeleted;
    void delete(String p) {
      final path = _os(p);
      try {
        retryOnWindowsLockSync(() => File(path).deleteSync());
      } on FileSystemException catch (e) {
        // already gone is fine
        if (FileSystemEntity.typeSync(path, followLinks: false) != FileSystemEntityType.notFound) {
          undeleted ??= e;
        }
      }
    }

    final deferred = <String>[];
    for (final p in toDelete) {
      if (names.contains(caseFoldKey(p))) {
        delete(p);
      } else {
        deferred.add(p);
      }
    }

    var chmodWarned = false;
    void chmod(String p, bool x) {
      if (!setExecutable(_os(p), x) && !chmodWarned) {
        chmodWarned = true;
        warnings.add('chmod refused: $p');
      }
    }

    final sources = _localSources(local, scan);
    final total = need;
    var done = 0;
    var filesDone = 0;
    // the hashes just computed by the scan, for the files that remain
    final cacheOut = Map<String, CacheEntry>.of(scan.cache.entries)
      ..removeWhere((k, _) => remote[k] == null);
    await _forEachLimited(toWrite, parallel, (p) async {
      ct.check();
      final e = remote[p]!;
      await _writeFile(p, e, sources, ct, (n) {
        done += n;
        _byteProgress(
          SyncProgress(
            'download',
            done: done,
            total: total,
            files: filesDone,
            totalFiles: toWrite.length,
          ),
        );
      });
      if (e.x) chmod(p, true);
      final st = FileStat.statSync(_os(p));
      cacheOut[p] = CacheEntry(
        size: e.size,
        mtime: st.modified.microsecondsSinceEpoch,
        h: e.h,
        chunks: e.chunks,
        x: e.x,
      );
      filesDone++;
    });
    for (final p in chmodOnly) {
      chmod(p, remote[p]!.x);
      final c = cacheOut[p];
      if (c != null) {
        cacheOut[p] = CacheEntry(
          size: c.size,
          mtime: c.mtime,
          h: c.h,
          chunks: c.chunks,
          x: remote[p]!.x,
        );
      }
    }
    deferred.forEach(delete);
    if (undeleted != null) throw undeleted!;
    _pruneEmptyDirs(ex);

    await state.saveBase(Base(space, remoteN, remoteDigest, remote, pull: pullId));
    await state.saveCache(HashCache(cacheOut));
    await state.clearPullTarget();
    return PullResult(
      n: remoteN,
      written: toWrite.length,
      deleted: toDelete.length,
      backup: backup,
      warnings: warnings,
    );
  }

  /// Copies the files at risk into `.minesync/backup/<date>/` before
  /// overwriting them. A file of [mayFail] (skipped by the scan) that cannot
  /// be copied does not interrupt: it ends up in the returned list, and must
  /// not be overwritten.
  Future<(String?, List<String>)> _backup(List<String> paths, Set<String> mayFail) async {
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-').split('.').first;
    final dir = '${state.backupDir}${Platform.pathSeparator}$stamp';
    final failed = <String>[];
    for (final p in paths) {
      final dst = File(Platform.isWindows ? '$dir\\${p.replaceAll('/', r'\')}' : '$dir/$p');
      dst.parent.createSync(recursive: true);
      try {
        await File(_os(p)).copy(dst.path);
      } on FileSystemException {
        if (!mayFail.contains(p)) rethrow;
        failed.add(p);
      }
    }
    if (failed.length == paths.length) {
      // no copy: there is no backup to point to
      try {
        Directory(dir).deleteSync(recursive: true);
      } on FileSystemException {
        // an empty folder remains
      }
      return (null, failed);
    }
    return (dir, failed);
  }

  /// Where to find the bytes of a blob locally: chunks of large files already
  /// present (a region file changes by a few chunks between two generations)
  /// and whole files with the same content.
  Map<String, (String, int, int)> _localSources(Manifest local, ScanResult scan) {
    final out = <String, (String, int, int)>{};
    for (final e in local.files.entries) {
      final c = e.value.chunks;
      if (c == null) {
        out[e.value.h] = (_os(e.key), 0, e.value.size);
      } else {
        var off = 0;
        for (final k in c) {
          out[k.h] = (_os(e.key), off, k.size);
          off += k.size;
        }
      }
    }
    return out;
  }

  /// Rebuilds a file in a temporary next to the destination, verifying every
  /// blob and the hash of the whole, then renames it.
  Future<void> _writeFile(
    String rel,
    FileEntry e,
    Map<String, (String, int, int)> sources,
    CancelToken ct,
    void Function(int) progress,
  ) async {
    final target = _os(rel);
    final parent = File(target).parent;
    if (FileSystemEntity.typeSync(parent.path) == FileSystemEntityType.file) {
      parent.deleteSync(); // a local file in place of a hub folder
    }
    parent.createSync(recursive: true);
    if (FileSystemEntity.typeSync(target, followLinks: false) == FileSystemEntityType.directory) {
      Directory(target).deleteSync(recursive: true);
    }
    final tmp = tempPathFor(target);
    final out = await File(tmp).open(mode: FileMode.writeOnly);
    final whole = backend.newCtx();
    try {
      final parts = e.chunks ?? [Chunk(e.h, e.size)];
      for (final part in parts) {
        ct.check();
        final bytes = await _fetchPart(part, sources, progress);
        whole.update(bytes);
        await out.writeFrom(bytes);
      }
      final got = hex(whole.finish());
      if (got != e.h) {
        throw SyncException(
          SyncErrorKind.corruptDownload,
          path: rel,
          message: 'file hash mismatch',
        );
      }
      await out.flush();
      await out.close();
      await commitTemp(tmp, target);
    } catch (_) {
      try {
        await out.close();
      } on Object {
        // already closed
      }
      try {
        File(tmp).deleteSync();
      } on FileSystemException {
        // not there
      }
      rethrow;
    } finally {
      whole.dispose();
    }
  }

  /// Bytes of a blob: from the local copy if present and still valid,
  /// otherwise from the hub, verified against the hash in every case.
  Future<Uint8List> _fetchPart(
    Chunk part,
    Map<String, (String, int, int)> sources,
    void Function(int) progress,
  ) async {
    final src = sources[part.h];
    if (src != null && src.$3 == part.size) {
      try {
        final f = await File(src.$1).open();
        try {
          await f.setPosition(src.$2);
          final b = await f.read(part.size);
          if (b.length == part.size && sha256Hex(b) == part.h) {
            progress(b.length);
            return b;
          }
        } finally {
          await f.close();
        }
      } on FileSystemException {
        // gone or changed: download it
      }
    }
    return _retry(() async {
      final buf = BytesBuilder(copy: false);
      var reported = 0;
      await client.downloadBlob(
        part.h,
        buf.add,
        size: part.size,
        onProgress: (n) {
          reported += n;
          progress(n);
        },
      );
      final b = buf.takeBytes();
      if (b.length != part.size || sha256Hex(b) != part.h) {
        progress(-reported);
        throw SyncException(SyncErrorKind.corruptDownload, message: 'blob ${part.h} mismatch');
      }
      return b;
    });
  }

  void _pruneEmptyDirs(Exclusions ex) {
    bool prune(Directory d, String rel) {
      var empty = true;
      for (final e in d.listSync(followLinks: false)) {
        final name = e.path.substring(e.path.lastIndexOf(Platform.pathSeparator) + 1);
        final childRel = rel.isEmpty ? name : '$rel/$name';
        if (e is Directory &&
            !(rel.isEmpty && name.startsWith(reservedPrefix)) &&
            !ex.excludesDir(childRel)) {
          if (!prune(e, childRel)) empty = false;
        } else {
          empty = false;
        }
      }
      if (empty && rel.isNotEmpty) {
        try {
          d.deleteSync();
        } on FileSystemException {
          return false;
        }
      }
      return empty;
    }

    prune(Directory(root), '');
  }

  // --- push -------------------------------------------------------------------

  /// Checks that the local copy starts from the hub head and returns the
  /// base and the effective exclusions. With [over] that base is used
  /// instead of the stored one (see [push]'s `onTopOf`).
  Future<(Base, Exclusions)> _checkBase({Base? over}) async {
    await _adoptInflight();
    final details = await _api(() => client.space(space));
    final headN = details.summary.headN;
    final headDigest = details.summary.headDigest;
    var base = over ?? state.loadBase(space);
    if (over == null && state.interruptedPull(space) != null) {
      throw SyncException(
        SyncErrorKind.staleBase,
        base: base?.n,
        head: headN,
        message: 'pull interrupted',
      );
    }
    if (base == null) {
      if (headN != 0) {
        throw SyncException(SyncErrorKind.staleBase, head: headN, message: 'no local base');
      }
      base = Base(space, 0, emptyDigest, Manifest.empty);
    }
    if (base.n != headN || base.digest != headDigest) {
      throw SyncException(SyncErrorKind.staleBase, base: base.n, head: headN, message: 'hub moved');
    }
    _guard = details.settings?.protection ?? const ProtectionSettings();
    final ex = _known = Exclusions(details.exclusions);
    return (base, ex);
  }

  /// Space exclusions read from the hub at the last successful pull or base
  /// check, or null if not yet read.
  Exclusions? _known;

  /// Base and exclusions without asking the hub, if the exclusions are
  /// already known and the local state is complete (one base and no
  /// interrupted pull); otherwise null.
  (Base, Exclusions)? _localBase() {
    final ex = _known;
    if (ex == null || state.interruptedPull(space) != null) return null;
    final base = state.loadBase(space);
    return base == null ? null : (base, ex);
  }

  /// Threshold of the space's deletion guard («Admin › Protection», with the
  /// space's rule if any): the same as the hub's, so it stops before
  /// uploading anything and with the file list.
  ProtectionSettings _guard = const ProtectionSettings();

  /// Manifest to upload: the scan's, with the base version for skipped files
  /// (a locked file must not disappear for everyone).
  (Manifest, List<String>) _manifestFor(ScanResult scan, Base base, bool confirmMassDelete) {
    final files = Map<String, FileEntry>.of(scan.manifest.files);
    final kept = <String>[];
    for (final p in scan.skipped) {
      final b = base.manifest[p];
      if (b != null && !files.containsKey(p) && caseCollisions([...files.keys, p]).isEmpty) {
        files[p] = b;
        kept.add(p);
      }
    }
    // without re-inserted files the scan manifest, already validated, holds:
    // rebuilding it costs seconds on a large world, with the server in save-off
    final manifest = kept.isEmpty ? scan.manifest : Manifest(files);
    if (manifest.isEmpty && !base.manifest.isEmpty && !confirmMassDelete) {
      throw SyncException(
        SyncErrorKind.massDelete,
        removed: base.manifest.files.keys.toList(),
        message: 'local folder is empty',
      );
    }
    final total = base.manifest.length;
    if (!confirmMassDelete && total > 0 && total >= _guard.massDeleteMinFiles) {
      final removed = [
        for (final p in base.manifest.files.keys)
          if (manifest[p] == null) p,
      ];
      if (removed.length > total * _guard.massDeleteRatio) {
        throw SyncException(
          SyncErrorKind.massDelete,
          removed: removed,
          message: 'the push removes ${removed.length} of $total files',
        );
      }
    }
    return (manifest, kept);
  }

  /// Uploads the local state as a new generation. Needs the lock [lock];
  /// with [keepAlive] the engine keeps it alive with heartbeats for the
  /// whole push.
  ///
  /// With [onTopOf] (the hub's head) the folder goes up as a new generation
  /// over it instead of over the local base: «keep mine» after a conflict.
  /// The local base, and an interrupted pull's `pull.json`, change only once
  /// the commit succeeds: if the upload fails they still describe the
  /// conflict, which is asked again, instead of a base the files never had.
  Future<PushResult> push({
    required LockGrant lock,
    String message = '',
    GenerationKind kind = GenerationKind.push,
    bool confirmMassDelete = false,
    bool keepAlive = true,
    LockInfo Function()? lockInfo,
    CancelToken? cancel,
    Base? onTopOf,
  }) async {
    final ct = cancel ?? CancelToken();
    final (base, ex) = await _checkBase(over: onTopOf);
    final scan = await _scan(ex);
    ct.check();
    final (manifest, kept) = _manifestFor(scan, base, confirmMassDelete);
    if (manifest.digest() == base.digest) {
      if (onTopOf != null) await _settleOnTop(onTopOf);
      await state.saveCache(scan.cache);
      return PushResult(generation: null, uploaded: 0, kept: kept);
    }
    final sources = _localSources(scan.manifest, scan);
    final r = await _upload(
      base: base,
      manifest: manifest,
      lock: lock,
      message: message,
      kind: kind,
      confirmMassDelete: confirmMassDelete,
      keepAlive: keepAlive,
      lockInfo: lockInfo,
      ct: ct,
      open: (h, size) {
        final src = sources[h];
        if (src == null) {
          throw SyncException(SyncErrorKind.blobRejected, message: 'blob $h not available locally');
        }
        return File(src.$1).openRead(src.$2, src.$2 + src.$3);
      },
    );
    if (onTopOf != null) await state.clearPullTarget();
    await state.saveCache(scan.cache);
    return PushResult(generation: r.$1, uploaded: r.$2, kept: kept);
  }

  /// [push] over [onTop] with nothing to upload (the folder is already the
  /// head): the head becomes the base.
  Future<void> _settleOnTop(Base onTop) async {
    await state.saveBase(onTop);
    await state.clearPullTarget();
  }

  /// begin → missing blobs (read with [open]) → commit, with the lock kept
  /// alive if requested. Updates the base.
  Future<(GenerationSummary, int)> _upload({
    required Base base,
    required Manifest manifest,
    required LockGrant lock,
    required String message,
    required GenerationKind kind,
    required bool confirmMassDelete,
    required bool keepAlive,
    required LockInfo Function()? lockInfo,
    required CancelToken ct,
    required Stream<List<int>> Function(String hash, int size) open,
    int limit = 0,
  }) async {
    LockKeeper? keeper;
    if (keepAlive) {
      keeper = LockKeeper(client, space, lock, cancel: ct, info: lockInfo)..start();
    }
    try {
      final started = await _api(
        () => client.beginPush(
          space,
          PushBegin(
            parent: base.n,
            parentDigest: base.digest,
            lockToken: lock.token,
            manifest: manifest,
            message: message,
            kind: kind,
            confirmMassDelete: confirmMassDelete,
          ),
        ),
      );
      ct.check();
      final sizes = <String, int>{};
      for (final e in manifest.files.values) {
        for (final c in e.chunks ?? [Chunk(e.h, e.size)]) {
          sizes[c.h] = c.size;
        }
      }
      final total = started.missing.fold<int>(0, (a, h) => a + (sizes[h] ?? 0));
      var done = 0;
      // one bucket for all parallel uploads: the limit applies to the total,
      // not to each blob
      final bucket = Throttle(limit);
      // zstd with hubs from 0.1.8, which store it as it is; gzip before
      final coding = started.encodings.contains(BlobCoding.zstd.header)
          ? BlobCoding.zstd
          : BlobCoding.gzip;
      await _forEachLimited(started.missing, math.min(parallel, 4), (h) async {
        ct.check();
        final size = sizes[h]!;
        // a blob is at most one chunk: it is read whole and, if worthwhile,
        // travels compressed (compression runs in another isolate)
        final raw = size <= gzipMaxBlob ? await _readAll(open(h, size)) : null;
        final z = raw == null ? null : await compressIfWorth(raw, coding);
        final body = z ?? raw;
        var sent = 0;
        await _api(() async {
          done -= sent;
          sent = 0;
          var wire = 0;
          await client.uploadBlob(
            started.pushId,
            h,
            body?.length ?? size,
            bucket.apply(body == null ? open(h, size) : _slices(body)),
            abort: ct.whenCancelled,
            encoding: z == null ? null : coding,
            onProgress: (n) {
              // progress counts the file's bytes, not the compressed ones
              wire += n;
              final now = body == null ? wire : wire * size ~/ body.length;
              done += now - sent;
              sent = now;
              _byteProgress(SyncProgress('upload', done: done, total: total));
            },
          );
        }, retryOn: _transient);
      });
      ct.check();
      onProgress?.call(SyncProgress('commit', done: total, total: total));
      // if the response is lost beyond the retries, the next round recognises
      // the generation as its own instead of seeing a hub that moved on
      await state.saveInflight(Inflight(started.pushId, base.n, base.digest, manifest.digest()));
      final gen = await _api(() => client.commitPush(started.pushId), retryOn: _transient);
      await state.saveBase(Base(space, gen.n, gen.digest, manifest));
      await state.clearInflight();
      return (gen, started.missing.length);
    } on SyncException {
      rethrow;
    } catch (e) {
      // a network error after a cancellation for a lost lock: the reason counts
      ct.check();
      rethrow;
    } finally {
      keeper?.stop();
    }
  }

  /// A commit left without a response: if the hub did it (the generation
  /// after the base has the digest of the uploaded manifest) it becomes the
  /// base, so one's own changes look neither like a hub that moved on nor
  /// like local work to save. If it is not there, or is another, the record
  /// is discarded.
  Future<void> _adoptInflight() async {
    final f = state.loadInflight();
    if (f == null) return;
    final base = state.loadBase(space);
    final (n, digest) = base == null ? (0, emptyDigest) : (base.n, base.digest);
    if (n == f.parentN && digest == f.parentDigest) {
      final Generation g;
      try {
        g = await _retry(() => client.generation(space, n: f.parentN + 1));
      } on ApiError catch (e) {
        if (e.code != ErrorCode.notFound) throw _translate(e);
        await state.clearInflight();
        return;
      }
      if (g.digest == f.digest && g.manifest.digest() == f.digest) {
        await state.saveBase(Base(space, g.n, g.digest, g.manifest));
      }
    }
    await state.clearInflight();
  }

  static Future<Uint8List> _readAll(Stream<List<int>> s) async {
    final b = BytesBuilder(copy: false);
    await for (final c in s) {
      b.add(c);
    }
    return b.takeBytes();
  }

  /// [b] in 64 KiB pieces: the bandwidth limit and progress stay smooth.
  static Stream<List<int>> _slices(Uint8List b) async* {
    for (var i = 0; i < b.length; i += 64 << 10) {
      yield Uint8List.sublistView(b, i, math.min(b.length, i + (64 << 10)));
    }
  }

  // --- snapshot and outbox ----------------------------------------------------

  /// Freezes the local state: copies into the outbox the blobs changed since
  /// the base and writes `pending.json`. To be called with the server paused
  /// (save-off): it lasts as long as copying the changed pieces, not as long
  /// as the upload. Returns null if nothing changed.
  ///
  /// With the exclusions already known it asks the hub nothing: with the
  /// network down the server does not stay in save-off for all the retries.
  /// The comparison with the hub head is done by [pushSnapshot].
  Future<Snapshot?> snapshot({bool confirmMassDelete = false}) async {
    final (base, ex) = _localBase() ?? await _checkBase();
    final scan = await _scan(ex, snapshot: true);
    final (manifest, kept) = _manifestFor(scan, base, confirmMassDelete);
    if (manifest.digest() == base.digest) {
      await state.saveCache(scan.cache);
      return null;
    }
    final known = base.manifest.blobs;
    final sources = _localSources(scan.manifest, scan);
    final fresh = <String, (String, int, int)>{};
    for (final e in manifest.files.values) {
      for (final c in e.chunks ?? [Chunk(e.h, e.size)]) {
        if (!known.contains(c.h) && sources[c.h] != null) fresh[c.h] = sources[c.h]!;
      }
    }
    final need = fresh.values.fold<int>(0, (a, s) => a + s.$3);
    Directory(state.outboxDir).createSync(recursive: true);
    final free = diskSpace(state.outboxDir).free;
    if (free < need + localDiskMargin) {
      throw SyncException(SyncErrorKind.outboxNoSpace, message: 'need $need bytes, free $free');
    }
    final skipped = <String>[];
    for (final e in fresh.entries) {
      final dst = '${state.outboxDir}${Platform.pathSeparator}${e.key}';
      if (File(dst).existsSync()) continue;
      final b = await _readVerified(e.value, e.key);
      if (b == null) {
        // the file changed after the scan: it stays out of this snapshot
        skipped.add(e.key);
        continue;
      }
      await writeAtomic(dst, b);
    }
    if (skipped.isNotEmpty) {
      // without those pieces the snapshot is not consistent: redo it next time
      throw const SyncException(
        SyncErrorKind.snapshotStale,
        message: 'files changed while copying',
      );
    }
    final snap = Snapshot(base.n, base.digest, manifest, DateTime.now().toUtc(), kept);
    await state.savePending(space, snap);
    await state.saveCache(scan.cache);
    return snap;
  }

  /// Uploads the pending snapshot, if there is one. Blobs come from the
  /// outbox; if the hub asks for one that was thought to be there already
  /// (e.g. collected by the GC), it is taken from the live file only if it
  /// still has the same content.
  Future<PushResult?> pushSnapshot({
    required LockGrant lock,
    String message = '',
    GenerationKind kind = GenerationKind.autosave,
    bool keepAlive = true,
    LockInfo Function()? lockInfo,
    CancelToken? cancel,
  }) async {
    final snap = state.loadPending(space);
    if (snap == null) return null;
    final ct = cancel ?? CancelToken();
    final Base base;
    try {
      (base, _) = await _checkBase();
    } on SyncException catch (e) {
      // the hub moved on: the snapshot is no longer needed (the local files,
      // which contain the same changes, stay where they are)
      if (e.kind == SyncErrorKind.staleBase) await clearOutbox();
      rethrow;
    }
    if (base.n != snap.baseN || base.digest != snap.baseDigest) {
      await clearOutbox();
      throw SyncException(SyncErrorKind.staleBase, base: snap.baseN, head: base.n);
    }
    // index of pieces in the live files, for blobs not copied
    final live = <String, (String, int, int)>{};
    for (final e in snap.manifest.files.entries) {
      var off = 0;
      for (final c in e.value.chunks ?? [Chunk(e.value.h, e.value.size)]) {
        live[c.h] = (_os(e.key), off, c.size);
        off += c.size;
      }
    }
    final r = await _upload(
      base: base,
      manifest: snap.manifest,
      lock: lock,
      message: message,
      kind: kind,
      confirmMassDelete: false,
      keepAlive: keepAlive,
      lockInfo: lockInfo,
      ct: ct,
      limit: uploadLimit,
      open: (h, size) {
        final f = File('${state.outboxDir}${Platform.pathSeparator}$h');
        if (f.existsSync()) return f.openRead();
        final src = live[h];
        if (src == null) {
          throw SyncException(SyncErrorKind.snapshotStale, message: 'blob $h not available');
        }
        return Stream.fromFuture(
          _readVerified(src, h).then(
            (b) =>
                b ?? (throw SyncException(SyncErrorKind.snapshotStale, message: 'blob $h changed')),
          ),
        );
      },
    );
    await clearOutbox();
    return PushResult(generation: r.$1, uploaded: r.$2, kept: snap.kept);
  }

  /// Empties the outbox and forgets the pending snapshot.
  ///
  /// Never throws: it runs right before the final upload, after a crash and
  /// after every background upload, and on Windows Defender or the indexer
  /// can hold a freshly written blob for a moment. Every deletion is retried
  /// ([retryOnWindowsLock]); what is still left is harmless. Blobs are named
  /// by their hash and written atomically, so a leftover one is still valid
  /// for a later snapshot. A leftover `pending.json` is tied to the base it
  /// was taken from: once the next upload moves the base on,
  /// [pushSnapshot] finds it stale and drops it; if no upload succeeds, the
  /// next session uploads it before the newer local files, which only adds a
  /// generation. Before this an error here skipped the final upload, and the
  /// session ended with the world only on this PC.
  Future<void> clearOutbox() async {
    await state.clearPending();
    final d = Directory(state.outboxDir);
    try {
      await retryOnWindowsLock(() async {
        if (d.existsSync()) await d.delete(recursive: true);
      });
    } on FileSystemException {
      // left for the next clear, see above
    }
  }

  /// Reads a piece of a file and returns it only if it still has the
  /// expected hash.
  Future<Uint8List?> _readVerified((String, int, int) src, String h) async {
    try {
      final f = await File(src.$1).open();
      try {
        await f.setPosition(src.$2);
        final b = await f.read(src.$3);
        return b.length == src.$3 && sha256Hex(b) == h ? b : null;
      } finally {
        await f.close();
      }
    } on FileSystemException {
      return null;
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
