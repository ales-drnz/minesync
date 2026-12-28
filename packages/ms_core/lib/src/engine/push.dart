part of '../engine.dart';

/// Push: the local changes become a new generation.
extension SyncPush on SyncEngine {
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

  /// Base and exclusions without asking the hub, if the exclusions are
  /// already known and the local state is complete (one base and no
  /// interrupted pull); otherwise null.
  (Base, Exclusions)? _localBase() {
    final ex = _known;
    if (ex == null || state.interruptedPull(space) != null) return null;
    final base = state.loadBase(space);
    return base == null ? null : (base, ex);
  }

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
        }, retryOn: SyncEngine._transient);
      });
      ct.check();
      onProgress?.call(SyncProgress('commit', done: total, total: total));
      // if the response is lost beyond the retries, the next round recognises
      // the generation as its own instead of seeing a hub that moved on
      await state.saveInflight(Inflight(started.pushId, base.n, base.digest, manifest.digest()));
      final gen = await _api(
        () => client.commitPush(started.pushId),
        retryOn: SyncEngine._transient,
      );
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
        if (e.code != ErrorCode.notFound) throw SyncEngine._translate(e);
        await state.clearInflight();
        return;
      }
      if (g.digest == f.digest && g.manifest.digest() == f.digest) {
        await state.saveBase(Base(space, g.n, g.digest, g.manifest));
      }
    }
    await state.clearInflight();
  }
}

Future<Uint8List> _readAll(Stream<List<int>> s) async {
  final b = BytesBuilder(copy: false);
  await for (final c in s) {
    b.add(c);
  }
  return b.takeBytes();
}

/// [b] in 64 KiB pieces: the bandwidth limit and progress stay smooth.
Stream<List<int>> _slices(Uint8List b) async* {
  for (var i = 0; i < b.length; i += 64 << 10) {
    yield Uint8List.sublistView(b, i, math.min(b.length, i + (64 << 10)));
  }
}
