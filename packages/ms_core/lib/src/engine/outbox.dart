part of '../engine.dart';

/// Snapshots of a running server and the outbox they wait in.
extension SyncOutbox on SyncEngine {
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
}
