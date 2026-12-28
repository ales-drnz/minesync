part of '../store.dart';

/// Push sessions: begin, blob uploads, commit, abort.
extension StorePush on HubStore {
  PushSession _push(Identity who, String pushId) {
    final p = _pushes[pushId];
    if (p == null || p.memberId != who.id) {
      if (_expired.contains(pushId)) {
        throw ApiError(ErrorCode.pushExpired, 'push $pushId expired');
      }
      throw ApiError(ErrorCode.notFound, 'push $pushId: not found');
    }
    if (_isExpired(p)) {
      unawaited(_dropPush(p, expired: true));
      throw ApiError(ErrorCode.pushExpired, 'push $pushId expired');
    }
    return p;
  }

  bool _isExpired(PushSession p) {
    final idle = clock.monoMs() - p.lastActivity;
    return switch (p.status) {
      PushStatus.open => idle > options.pushIdle.inMilliseconds,
      PushStatus.committed => idle > options.committedKeep.inMilliseconds,
    };
  }

  Future<void> _dropPush(PushSession p, {required bool expired}) async {
    if (_pushes.remove(p.id) == null) return;
    if (p.status == PushStatus.open) _sweepNeeded = true;
    if (expired && p.status == PushStatus.open) {
      _expired.add(p.id);
      if (_expired.length > 1000) _expired.remove(_expired.first);
    }
    try {
      await File('$pushesDir/${p.id}.json').delete();
    } on FileSystemException {
      // already gone
    }
  }

  /// Removes the expired sessions (runs every minute).
  Future<void> expirePushes() async {
    for (final p in _pushes.values.where(_isExpired).toList()) {
      await _dropPush(p, expired: true);
    }
  }

  /// Open sessions (tests and diagnostics).
  /// Blob hashes held in memory by all the push sessions (tests and
  /// diagnostics): only the open ones should weigh.
  int get pushHashesInMemory => _pushes.values.fold(0, (n, p) => n + p.sizes.length);

  int get openPushes => _pushes.values.where((p) => p.status == PushStatus.open).length;

  /// Starts a push. Checks in order: the space exists, valid paths (already
  /// done by the manifest decoder, and damaged files must be in the
  /// manifest), the token is the lock's, parent and parentDigest are the
  /// head, mass-delete guard, disk space.
  Future<PushStarted> begin(
    Identity who, {
    required bool admin,
    required String id,
    required PushBegin b,
  }) {
    final st = _space(id);
    if (b.kind == GenerationKind.restore) {
      throw const ApiError(
        ErrorCode.badRequest,
        'kind restore is reserved to the restore endpoint',
      );
    }
    for (final d in b.damaged) {
      if (b.manifest[d.path] == null) {
        throw ApiError(
          ErrorCode.badPath,
          'damaged file "${d.path}" is not in the manifest',
          details: {'path': d.path, 'reason': 'notInManifest'},
        );
      }
    }
    if (b.confirmMassDelete && !admin) {
      throw const ApiError(ErrorCode.forbidden, 'only an admin can confirm a mass delete');
    }
    for (final MapEntry(key: path, value: e) in b.manifest.files.entries) {
      for (final (h, size) in e.chunks?.map((c) => (c.h, c.size)) ?? [(e.h, e.size)]) {
        if (size > options.blobMax) {
          throw ApiError(
            ErrorCode.tooLarge,
            'blob $h of "$path" declares $size bytes, at most ${options.blobMax} are allowed',
            details: {'path': path, 'size': size, 'limit': options.blobMax},
          );
        }
      }
    }
    return st.mutex.run(() async {
      _space(id);
      final l = st.lock;
      if (l == null || l.token != b.lockToken) {
        if (l != null && !l.isStale(clock, options.lockTtl)) throw _lockedBy(st, l);
        throw ApiError(ErrorCode.locked, 'space $id: pushing needs the lock');
      }
      if (b.parent != st.headN || b.parentDigest != st.headDigest) {
        throw ApiError(
          ErrorCode.staleBase,
          'generation ${b.parent} is not the head of $id (head is ${st.headN})',
          details: {'head': st.headN, 'digest': st.headDigest},
        );
      }
      final eff = effectiveSettings(st);
      final total = st.headManifest.length;
      var removed = 0;
      for (final p in st.headManifest.files.keys) {
        if (b.manifest[p] == null) removed++;
      }
      if (total >= eff.massDeleteMinFiles &&
          removed > total * eff.massDeleteRatio &&
          !b.confirmMassDelete) {
        throw ApiError(
          ErrorCode.massDelete,
          'the push removes $removed of $total files',
          details: {'removed': removed, 'total': total},
        );
      }
      checkDisk();
      // at most N open sessions per member: the oldest is closed
      final mine =
          _pushes.values.where((p) => p.memberId == who.id && p.status == PushStatus.open).toList()
            ..sort((a, c) => a.lastActivity.compareTo(c.lastActivity));
      for (var i = 0; i <= mine.length - options.maxPushesPerMember; i++) {
        await _dropPush(mine[i], expired: true);
      }
      final p = PushSession(
        id: _randomId(16),
        space: id,
        memberId: who.id,
        author: who.name,
        lockToken: b.lockToken,
        parent: b.parent,
        parentDigest: b.parentDigest,
        message: b.message,
        kind: b.kind,
        createdAt: clock.wallMs(),
        lastActivity: clock.monoMs(),
        manifest: b.manifest,
        damaged: b.damaged,
      );
      // first it is registered (the GC sees it), then we look at what is missing
      _pushes[p.id] = p;
      _pin(p.sizes.keys);
      final missing = [
        for (final MapEntry(key: h, value: size) in p.sizes.entries)
          if (!blobs.hasSized(h, size)) h,
      ];
      try {
        // it contains the lock token: 0600 like lock.json
        await writeJsonAtomic('$pushesDir/${p.id}.json', p.toJson(), mode: 0x180);
      } catch (_) {
        _pushes.remove(p.id);
        rethrow;
      }
      l.name = who.name;
      return PushStarted(pushId: p.id, missing: missing, encodings: blobEncodings);
    });
  }

  /// Receives a blob of a push. True if it was written, false if it was
  /// already there. With [zstd] the body is the client's zstd frame, kept
  /// as it is ([BlobStore.putZstd]); otherwise the raw (or already
  /// gunzipped) bytes.
  Future<bool> upload(
    Identity who,
    String pushId,
    String hash,
    Stream<List<int>> body, {
    int contentLength = -1,
    bool zstd = false,
  }) async {
    final p = _push(who, pushId);
    if (p.status == PushStatus.committed) {
      // already in the generation: nothing to do. Sizes are no longer kept
      // after the commit: the body is discarded with a one-block cap
      await _drain(
        body,
        contentLength >= 0 && contentLength <= chunkMax ? contentLength : chunkMax,
      );
      return false;
    }
    final size = p.sizes[hash];
    if (size == null) {
      throw ApiError(ErrorCode.badRequest, 'blob $hash is not part of push $pushId');
    }
    if (contentLength > size) {
      throw ApiError(
        ErrorCode.tooLarge,
        'blob $hash: $contentLength bytes, the manifest declares $size',
        details: {'size': size},
      );
    }
    checkDisk();
    p.touch(clock);
    body = _idleLimited(body, hash);
    // a zstd frame is at most a few bytes longer than its content
    final cap = zstd ? size + 1024 : size;
    if (blobs.hasSized(hash, size)) {
      await _drain(body, cap);
      return false;
    }
    await blobs.uploads.acquire();
    try {
      p.touch(clock);
      if (blobs.hasSized(hash, size)) {
        await _drain(body, cap);
        return false;
      }
      final touched = body.map((c) {
        p.touch(clock);
        return c;
      });
      await (zstd ? blobs.putZstd(hash, size, touched) : blobs.put(hash, size, touched));
    } finally {
      blobs.uploads.release();
    }
    p.touch(clock);
    return true;
  }

  /// [body] that fails after [StoreOptions.uploadIdle] without data.
  Stream<List<int>> _idleLimited(Stream<List<int>> body, String hash) {
    final idle = options.uploadIdle;
    return body.timeout(
      idle,
      onTimeout: (sink) {
        _log('hub: upload of $hash stalled for ${idle.inSeconds} s, aborted');
        sink
          ..addError(ApiError(ErrorCode.badRequest, 'upload stalled for ${idle.inSeconds} s'))
          ..close();
      },
    );
  }

  Future<void> _drain(Stream<List<int>> body, int max) async {
    var n = 0;
    await for (final c in body) {
      n += c.length;
      if (n > max) {
        throw ApiError(ErrorCode.tooLarge, 'body larger than the declared $max bytes');
      }
    }
  }

  /// Atomic commit; idempotent: the same push returns the same generation
  /// (with `replay` true) without creating another.
  Future<(GenerationSummary, bool)> commit(Identity who, String pushId) {
    final p = _push(who, pushId);
    final st = _spaces[p.space];
    if (st == null || st.deleted) {
      throw ApiError(ErrorCode.spaceGone, 'space ${p.space} was deleted');
    }
    return st.mutex.run(() async {
      if (st.deleted) throw ApiError(ErrorCode.spaceGone, 'space ${p.space} was deleted');
      p.touch(clock);
      if (p.status == PushStatus.committed) return (p.result!, true);
      if (st.headPushId == p.id && st.headSummary != null) {
        // the head is already this push: response lost after a crash
        await _markCommitted(p, st.headSummary!);
        return (st.headSummary!, true);
      }
      final l = st.lock;
      if (l == null || l.token != p.lockToken) {
        throw const ApiError(ErrorCode.lockLost, 'the lock was lost before the commit');
      }
      if (p.parent != st.headN || p.parentDigest != st.headDigest) {
        throw ApiError(
          ErrorCode.staleBase,
          'generation ${p.parent} is no longer the head of ${st.id} (head is ${st.headN})',
          details: {'head': st.headN, 'digest': st.headDigest},
        );
      }
      final m = p.manifest!;
      final release = _hold(p.sizes.keys);
      final GenerationSummary s;
      try {
        final missing = [
          for (final MapEntry(key: h, value: size) in p.sizes.entries)
            if (!blobs.hasSized(h, size)) h,
        ];
        if (missing.isNotEmpty) {
          throw ApiError(
            ErrorCode.pushIncomplete,
            '${missing.length} blobs are still missing',
            details: {'missing': missing.take(1000).toList()},
          );
        }
        s = await _commitGeneration(
          st,
          who: who,
          manifest: m,
          message: p.message,
          kind: p.kind,
          damaged: p.damaged,
          pushId: p.id,
        );
      } finally {
        release();
      }
      // the generation is already the head: an error here does not undo the
      // commit, and after a restart headPushId is enough to recognize the push
      try {
        await _markCommitted(p, s);
      } catch (e) {
        _log('hub: push ${p.id}: commit state not written: $e');
      }
      l.name = who.name;
      events.publish(
        EventType.push,
        space: st.id,
        actor: who.name,
        data: {'n': s.n, 'kind': s.kind.name, 'stats': s.stats.toJson()},
      );
      scheduleMaintenance();
      return (s, false);
    });
  }

  Future<void> _markCommitted(PushSession p, GenerationSummary s) async {
    p
      ..status = PushStatus.committed
      ..result = s
      ..manifest = null
      ..sizes = const {};
    await writeJsonAtomic('$pushesDir/${p.id}.json', p.toJson(), mode: 0x180);
  }

  Future<void> abort(Identity who, String pushId) async {
    final p = _push(who, pushId);
    if (p.status == PushStatus.committed) return;
    await _dropPush(p, expired: false);
  }
}
