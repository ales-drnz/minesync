part of '../store.dart';

/// Generations: history, reading, restoring, comparing, exporting.
extension StoreGenerations on HubStore {
  GenerationSummary _genZero(SpaceState st) => GenerationSummary(
    n: 0,
    parent: 0,
    digest: emptyDigest,
    authorId: '',
    author: '',
    message: '',
    ts: st.meta.createdAt,
    kind: GenerationKind.push,
    stats: const GenerationStats(files: 0, size: 0),
  );

  /// History, most recent first: generations with n < [before].
  Map<String, Object?> history(String id, {int? before, int limit = 50}) {
    final st = _space(id);
    final out = <GenerationSummary>[];
    for (final n in st.summaries.keys.toList().reversed) {
      if (before != null && n >= before) continue;
      out.add(st.summaries[n]!);
      if (out.length >= limit) break;
    }
    final more = out.isNotEmpty && st.summaries.firstKey()! < out.last.n;
    return {
      'generations': [for (final g in out) g.toJson()],
      'next': more ? out.last.n : null,
    };
  }

  /// A complete generation; null [n] = the head.
  Future<Generation> generation(String id, int? n) async {
    final st = _space(id);
    final k = n ?? st.headN;
    if (k == 0) return Generation(_genZero(st), Manifest.empty);
    if (!st.summaries.containsKey(k)) throw _genNotFound(k);
    try {
      return (await _gen(st, k)).gen;
    } on FileSystemException {
      throw _genNotFound(k);
    }
  }

  GenerationStats _stats(Manifest parent, Manifest m) {
    final d = ManifestDiff(parent, m);
    return GenerationStats(
      files: m.length,
      size: m.totalSize,
      added: d.added.length,
      changed: d.changed.length,
      removed: d.removed.length,
    );
  }

  /// Writes the generation and then moves the head. Must be called under the
  /// mutex.
  Future<GenerationSummary> _commitGeneration(
    SpaceState st, {
    required Identity who,
    required Manifest manifest,
    required String message,
    required GenerationKind kind,
    int? restoredFrom,
    String? restoredPath,
    List<DamagedFile> damaged = const [],
    String? pushId,
  }) async {
    final n = st.headN + 1;
    final summary = GenerationSummary(
      n: n,
      parent: st.headN,
      digest: manifest.digest(),
      authorId: who.id,
      author: who.name,
      message: message,
      ts: clock.wallMs(),
      kind: kind,
      stats: _stats(st.headManifest, manifest),
      restoredFrom: restoredFrom,
      restoredPath: restoredPath,
      damaged: damaged,
    );
    final gen = Generation(summary, manifest);
    await writeJsonAtomic(st.genPath(n), {...gen.toJson(), 'pushId': ?pushId});
    await writeJsonAtomic('${st.dir}/head.json', {'n': n, 'digest': summary.digest});
    st
      ..headN = n
      ..headDigest = summary.digest
      ..headManifest = manifest
      ..headSummary = summary
      ..headPushId = pushId;
    st.summaries[n] = summary;
    return summary;
  }

  List<String> _missingBlobs(Manifest m) => [
    for (final b in m.blobs)
      if (!blobs.has(b)) b,
  ];

  Future<GenerationSummary> restore(Identity who, String id, int n, {String message = ''}) {
    final st = _space(id);
    return st.mutex.run(() async {
      _space(id);
      // B-GEN-14: with a live lock, even the same admin's, a session may be
      // in progress on the current head and its push would end up in
      // stale_base
      final l = st.lock;
      if (l != null && !l.isStale(clock, options.lockTtl)) throw _lockedBy(st, l);
      checkDisk();
      if (n < 0 || n > st.headN || (n > 0 && !st.summaries.containsKey(n))) {
        throw _genNotFound(n);
      }
      final Manifest m;
      try {
        m = n == 0 ? Manifest.empty : (await _gen(st, n)).gen.manifest;
      } on FileSystemException {
        throw _genNotFound(n);
      }
      final release = _hold(m.blobs);
      final GenerationSummary s;
      try {
        final missing = _missingBlobs(m);
        if (missing.isNotEmpty) {
          throw ApiError(
            ErrorCode.blobsMissing,
            'generation $n: ${missing.length} blobs are missing',
            details: {'missing': missing.take(1000).toList()},
          );
        }
        s = await _commitGeneration(
          st,
          who: who,
          manifest: m,
          message: message.isEmpty ? 'restore of generation $n' : message,
          kind: GenerationKind.restore,
          restoredFrom: n,
        );
      } finally {
        release();
      }
      events.publish(
        EventType.restore,
        space: id,
        actor: who.name,
        data: {'n': s.n, 'restoredFrom': n},
      );
      scheduleMaintenance();
      return s;
    });
  }

  /// The most recent generation before [below] in which [path] exists and is
  /// not marked damaged, with its entry; null if none. Unreadable
  /// generations are skipped.
  Future<(int, FileEntry)?> _lastIntact(SpaceState st, String path, int below) async {
    for (final k in st.summaries.keys.toList().reversed) {
      if (k >= below) continue;
      final s = st.summaries[k]!;
      if (s.damaged.any((d) => d.path == path)) continue;
      try {
        final e = (await _gen(st, k)).gen.manifest[path];
        if (e != null) return (k, e);
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  /// Restores a single file (B-GEN-12, B-GEN-14): a new generation equal to
  /// the head with [req.path] taken from [req.from] (0 = the most recent
  /// intact one before the head). Refused with any live lock.
  Future<GenerationSummary> restoreFile(Identity who, String id, RestoreFileRequest req) {
    final st = _space(id);
    final problem = checkPath(req.path);
    if (problem != null) {
      throw ApiError(
        ErrorCode.badPath,
        'invalid path "${req.path}" (${problem.name})',
        details: {'path': req.path, 'reason': problem.name},
      );
    }
    if (req.from < 0) {
      throw const ApiError(ErrorCode.badRequest, 'from: invalid', details: {'field': 'from'});
    }
    return st.mutex.run(() async {
      _space(id);
      final l = st.lock;
      if (l != null && !l.isStale(clock, options.lockTtl)) throw _lockedBy(st, l);
      checkDisk();
      final int from;
      final FileEntry entry;
      if (req.from == 0) {
        final hit = await _lastIntact(st, req.path, st.headN);
        if (hit == null) {
          throw ApiError(
            ErrorCode.notFound,
            '${req.path}: no earlier intact version',
            details: {'path': req.path},
          );
        }
        (from, entry) = hit;
      } else {
        if (req.from > st.headN || !st.summaries.containsKey(req.from)) {
          throw _genNotFound(req.from);
        }
        final Manifest m;
        try {
          m = (await _gen(st, req.from)).gen.manifest;
        } on FileSystemException {
          throw _genNotFound(req.from);
        }
        final e = m[req.path];
        if (e == null) {
          throw ApiError(
            ErrorCode.notFound,
            '${req.path}: not in generation ${req.from}',
            details: {'path': req.path, 'generation': req.from},
          );
        }
        from = req.from;
        entry = e;
      }
      final release = _hold(entry.blobs);
      final GenerationSummary s;
      try {
        final missing = [
          for (final b in entry.blobs)
            if (!blobs.has(b)) b,
        ];
        if (missing.isNotEmpty) {
          throw ApiError(
            ErrorCode.blobsMissing,
            '${req.path}: ${missing.length} blobs are missing',
            details: {'missing': missing},
          );
        }
        final files = Map.of(st.headManifest.files)..[req.path] = entry;
        final m = Manifest(files);
        s = await _commitGeneration(
          st,
          who: who,
          manifest: m,
          message: req.message.isEmpty
              ? 'restore of ${req.path} from generation $from'
              : req.message,
          kind: GenerationKind.restore,
          restoredFrom: from,
          restoredPath: req.path,
          damaged: [
            for (final d in st.headSummary?.damaged ?? const <DamagedFile>[])
              if (d.path != req.path) d,
          ],
        );
      } finally {
        release();
      }
      events.publish(
        EventType.restoreFile,
        space: id,
        actor: who.name,
        data: {'n': s.n, 'restoredFrom': from, 'path': req.path},
      );
      scheduleMaintenance();
      return s;
    });
  }

  /// Differences of generation [n] with the previous one kept.
  Future<GenerationChanges> diff(String id, int n, {int limit = diffDefaultLimit}) async {
    final st = _space(id);
    if (n == 0) {
      return const GenerationChanges(
        n: 0,
        parent: 0,
        added: DiffSection.empty,
        changed: DiffSection.empty,
        removed: DiffSection.empty,
      );
    }
    final s = st.summaries[n];
    if (s == null) throw _genNotFound(n);
    final Generation g;
    try {
      g = (await _gen(st, n)).gen;
    } on FileSystemException {
      throw _genNotFound(n);
    }
    var parent = s.parent;
    if (parent != 0 && !st.summaries.containsKey(parent)) {
      parent = st.summaries.lastKeyBefore(n) ?? 0;
    }
    var pm = Manifest.empty;
    if (parent != 0) {
      try {
        pm = (await _gen(st, parent)).gen.manifest;
      } catch (e) {
        throw ApiError(ErrorCode.internal, 'generation $parent unreadable ($e)');
      }
    }
    final d = ManifestDiff(pm, g.manifest);
    DiffSection section(List<String> paths, DiffEntry Function(String) f) {
      final sorted = [...paths]..sort();
      return DiffSection(total: sorted.length, items: [for (final p in sorted.take(limit)) f(p)]);
    }

    final damaged = <DamagedReport>[];
    for (final f in s.damaged) {
      final hit = await _lastIntact(st, f.path, n);
      damaged.add(DamagedReport(file: f, lastIntact: hit?.$1));
    }
    return GenerationChanges(
      n: n,
      parent: parent,
      added: section(d.added, (p) => DiffEntry(path: p, size: g.manifest[p]!.size)),
      changed: section(
        d.changed,
        (p) => DiffEntry(path: p, size: g.manifest[p]!.size, prevSize: pm[p]!.size),
      ),
      removed: section(d.removed, (p) => DiffEntry(path: p, size: pm[p]!.size)),
      damaged: damaged,
    );
  }

  /// Prepares the ZIP export of generation [n] (null = the head): checks
  /// that all the blobs are there (`blobs_missing` otherwise, B-SPACE-03)
  /// and protects them from the GC until `release` is called.
  Future<({ZipPlan plan, String fileName, void Function() release})> exportZip(
    String id,
    int? n, {
    bool force64 = false,
  }) async {
    final st = _space(id);
    final g = await generation(id, n);
    final m = g.manifest;
    final release = leaseBlobs(m.blobs);
    try {
      final missing = _missingBlobs(m);
      if (missing.isNotEmpty) {
        throw ApiError(
          ErrorCode.blobsMissing,
          'generation ${g.n}: ${missing.length} blobs are missing',
          details: {'missing': missing.take(1000).toList()},
        );
      }
      final paths = m.files.keys.toList()..sort();
      final items = [
        for (final p in paths)
          ZipItem(name: p, size: m[p]!.size, blobs: m[p]!.blobs.toList(), exec: m[p]!.x),
      ];
      final plan = ZipPlan(
        items,
        time: DateTime.fromMillisecondsSinceEpoch(g.summary.ts),
        force64: force64,
      );
      return (plan: plan, fileName: '${st.id}-${g.n}.zip', release: release);
    } catch (_) {
      release();
      rethrow;
    }
  }
}
