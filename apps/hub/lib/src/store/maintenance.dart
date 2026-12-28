part of '../store.dart';

/// Retention, garbage collection and deletion of generations.
extension StoreMaintenance on HubStore {
  /// Schedules retention + GC after [StoreOptions.maintenanceDelay].
  void scheduleMaintenance() {
    _maintTimer?.cancel();
    _maintTimer = Timer(options.maintenanceDelay, () {
      _maintTimer = null;
      final f = maintenance().catchError(_maintenanceFailed);
      _maintRunning = f;
      f.whenComplete(() => _maintRunning = null).ignore();
    });
  }

  /// An automatic retention + GC that failed with an unexpected error (an
  /// I/O error while deleting, a full disk while writing head.json): it is
  /// logged and announced, at most once an hour, with a `gc.error` event
  /// carrying `error` instead of `generation`. The next commit tries again.
  MaintenanceReport _maintenanceFailed(Object e, StackTrace st) {
    _log('hub: retention/GC failed: $e\n$st');
    final now = clock.monoMs();
    if (now - _lastGcError >= const Duration(hours: 1).inMilliseconds) {
      _lastGcError = now;
      final msg = '$e';
      events.publish(
        EventType.gcError,
        data: {'error': msg.length > 300 ? '${msg.substring(0, 300)}…' : msg},
      );
    }
    return MaintenanceReport(error: '$e');
  }

  /// Retention rules of [st] according to settings [s] (already with the
  /// space's overrides).
  Set<int> _retainedBy(SpaceState st, List<int> ns, Settings s) {
    final ts = {for (final n in ns) n: st.summaries[n]?.ts ?? clock.wallMs()};
    return HubStore.retained(ts, head: st.headN, s: s, now: clock.now());
  }

  Set<int> _retention(SpaceState st, List<int> ns) => _retainedBy(st, ns, effectiveSettings(st));

  /// Manual cleanup: the head and the last [keep].
  Set<int> Function(SpaceState, List<int>) _keepNewest(int keep) =>
      (st, ns) => {
        st.headN,
        ...ns.where((n) => n > st.headN),
        ...ns.skip(max(0, ns.length - keep)),
      };

  /// True if retention would delete at least one generation: the in-memory
  /// summaries alone say so, without reading the manifests.
  Future<bool> _retentionDeletes() async {
    for (final st in _spaces.values.toList()) {
      if (st.deleted) continue;
      final ns = await _genNumbers(st);
      final keep = {
        ..._retention(st, ns),
        for (final p in _pushes.values)
          if (p.space == st.id && p.status == PushStatus.open) p.parent,
      };
      if (ns.any((n) => n < st.headN && !keep.contains(n))) return true;
    }
    return false;
  }

  /// Computes what would remain: reads every generation of every space (an
  /// unreadable one stops everything, B-GC-05). The generations an open push
  /// starts from always stay; the blobs of open pushes and exports count as
  /// used. [only] limits the deletions to those spaces.
  Future<_GcPlan> _plan(_KeepFn keepFor, {Set<SpaceState>? only}) async {
    final plan = _GcPlan();
    for (final st in _spaces.values.toList()) {
      final ns = await _genNumbers(st);
      final inUse = {
        for (final p in _pushes.values)
          if (p.space == st.id && p.status == PushStatus.open) p.parent,
      };
      final keep = only == null || only.contains(st) ? {...keepFor(st, ns), ...inUse} : ns.toSet();
      final del = <int>[];
      for (final n in ns) {
        final StoredGeneration g;
        try {
          g = await _gen(st, n);
        } catch (e) {
          if (st.deleted) break;
          final msg = 'space ${st.id}: generation $n unreadable ($e)';
          _log('hub: GC suspended: $msg');
          events.publish(EventType.gcError, space: st.id, data: {'generation': n});
          return plan..error = msg;
        }
        if (keep.contains(n) || n >= st.headN) {
          plan.referenced.addAll(g.gen.manifest.blobs);
        } else {
          del.add(n);
          final d = plan.doomed.putIfAbsent(st, () => {});
          for (final e in g.gen.manifest.files.values) {
            final chunks = e.chunks;
            if (chunks == null) {
              d[e.h] = e.size;
            } else {
              for (final c in chunks) {
                d[c.h] = c.size;
              }
            }
          }
        }
      }
      if (!st.deleted) plan.rows[st] = (ns: ns, del: del);
    }
    for (final p in _pushes.values) {
      if (p.status == PushStatus.open) plan.referenced.addAll(p.sizes.keys);
    }
    for (final l in _leases) {
      plan.referenced.addAll(l);
    }
    return plan;
  }

  /// Deletes the plan's generations and then the blobs nothing uses any more:
  /// all those on disk ([sweepAll]) or only those of the deleted
  /// generations.
  Future<MaintenanceReport> _apply(_GcPlan plan, {required bool sweepAll}) async {
    final report = MaintenanceReport();
    for (final e in plan.rows.entries) {
      if (e.value.del.isEmpty) continue;
      final st = e.key;
      await st.mutex.run(() async {
        if (st.deleted) return;
        for (final n in e.value.del) {
          if (n >= st.headN) continue;
          await File(st.genPath(n)).delete();
          st.summaries.remove(n);
          report.generationsDeleted++;
        }
        await fsyncDir(st.generationsDir);
      });
    }
    final candidates = sweepAll
        ? await blobs.list()
        : {for (final d in plan.doomed.values) ...d.keys};
    for (final l in _leases) {
      plan.referenced.addAll(l);
    }
    var i = 0;
    for (final h in candidates) {
      if (plan.referenced.contains(h)) continue;
      // check and deletion in the same event-loop turn: a begin cannot slip
      // in between
      if (_pinned.contains(h) || _held.containsKey(h) || _leased(h)) continue;
      final len = blobs.storedLength(h);
      if (blobs.deleteSync(h)) {
        report
          ..blobsDeleted += 1
          ..bytesFreed += len;
      }
      if (++i % 200 == 0) await Future<void>.delayed(Duration.zero);
    }
    return report;
  }

  /// Runs [body] as a GC: pins the blobs used in the meantime.
  Future<T> _asGc<T>(Future<T> Function() body) => _maint.run(() async {
    _gcRunning = true;
    _pinned.clear();
    try {
      return await body();
    } finally {
      _gcRunning = false;
      _pinned.clear();
    }
  });

  /// Retention of all the spaces and then GC of the unreferenced blobs. If
  /// any generation is unreadable it deletes nothing.
  Future<MaintenanceReport> maintenance() async {
    final report = await _asGc(() async {
      if (!_sweepNeeded && !await _retentionDeletes()) return MaintenanceReport();
      _sweepNeeded = false;
      final plan = await _plan(_retention);
      if (plan.error != null) {
        _sweepNeeded = true;
        return MaintenanceReport(error: plan.error);
      }
      final MaintenanceReport r;
      try {
        r = await _apply(plan, sweepAll: true);
      } catch (_) {
        _sweepNeeded = true;
        rethrow;
      }
      if (r.generationsDeleted > 0 || r.blobsDeleted > 0) {
        events.publish(
          EventType.gc,
          data: {
            'generations': r.generationsDeleted,
            'blobs': r.blobsDeleted,
            'bytes': r.bytesFreed,
          },
        );
      }
      return r;
    });
    _refreshUsageSoon();
    return report;
  }

  _KeepFn _keepFor({int? keep, Map<String, Object>? history, SpaceState? target}) {
    if (keep != null) return _keepNewest(keep);
    if (history == null) return _retention;
    return (st, ns) {
      // draft rules: on the overrides of the given space, or in place of the
      // global ones for whoever has no rules of their own
      if (target != null) {
        final ov = Map.of(st.meta.overrides);
        final own = st.meta.overrides['history'];
        ov['history'] = {if (own is Map<String, Object?>) ...own, ...history};
        return _retainedBy(st, ns, settings.withOverrides(ov));
      }
      // whoever has history rules of their own keeps the current ones whole
      if (st.meta.overrides['history'] is Map) return _retention(st, ns);
      return _retainedBy(
        st,
        ns,
        settings.withValues('history', history).withOverrides(st.meta.overrides),
      );
    };
  }

  /// Preview of a cleanup (nothing is deleted): [keep] = last N, [history] =
  /// draft retention rules, neither = the current rules. [spaceId] limits it
  /// to one space.
  Future<GcPreview> gcPreview({int? keep, Map<String, Object>? history, String? spaceId}) async {
    final target = spaceId == null ? null : _space(spaceId);
    return _maint.run(() async {
      final plan = await _plan(
        _keepFor(keep: keep, history: history, target: target),
        only: target == null ? null : {target},
      );
      if (plan.error != null) throw ApiError(ErrorCode.internal, plan.error!);
      final rows = <GcPreviewRow>[];
      for (final e in plan.rows.entries) {
        final st = e.key;
        if (target != null && st != target) continue;
        rows.add(
          GcPreviewRow(
            id: st.id,
            name: st.meta.name,
            now: e.value.ns.length,
            after: e.value.ns.length - e.value.del.length,
            bytes: plan.bytesOf(st),
            ownRules: keep == null && st.meta.overrides['history'] is Map,
          ),
        );
      }
      rows.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return GcPreview(
        keep: keep,
        spaces: rows,
        now: rows.fold(0, (a, r) => a + r.now),
        after: rows.fold(0, (a, r) => a + r.after),
        bytes: plan.bytes,
      );
    });
  }

  /// Cleanup now (admin): [keep] = last N of every space, otherwise the
  /// retention rules. Always publishes `gc` with whoever asked for it.
  Future<GcReport> gc(Identity who, {int? keep, String? spaceId}) async {
    final target = spaceId == null ? null : _space(spaceId);
    final r = await _asGc(() async {
      final plan = await _plan(_keepFor(keep: keep), only: target == null ? null : {target});
      if (plan.error != null) throw ApiError(ErrorCode.internal, plan.error!);
      return _apply(plan, sweepAll: true);
    });
    events.publish(
      EventType.gc,
      space: target?.id,
      actor: who.name,
      data: {
        'generations': r.generationsDeleted,
        'blobs': r.blobsDeleted,
        'bytes': r.bytesFreed,
        'keep': ?keep,
      },
    );
    _refreshUsageSoon(force: true);
    return r.toReport();
  }

  void _checkDeletable(SpaceState st, int n) {
    if (n == st.headN) {
      throw ApiError(ErrorCode.isHead, 'generation $n is the head', details: {'generation': n});
    }
    if (n <= 0 || !st.summaries.containsKey(n)) throw _genNotFound(n);
  }

  _KeepFn _allBut(SpaceState target, int n) =>
      (st, ns) => st == target ? (ns.toSet()..remove(n)) : ns.toSet();

  /// Bytes that would be freed by deleting generation [n].
  Future<int> freedBy(String id, int n) async {
    final st = _space(id);
    _checkDeletable(st, n);
    return _maint.run(() async {
      final plan = await _plan(_allBut(st, n), only: {st});
      if (plan.error != null) throw ApiError(ErrorCode.internal, plan.error!);
      return plan.bytesOf(st);
    });
  }

  /// Deletes a generation that is not the head (B-GEN-15) and the blobs only
  /// it used. Irreversible.
  Future<({int deleted, int bytes})> deleteGeneration(Identity who, String id, int n) async {
    final st = _space(id);
    _checkDeletable(st, n);
    final r = await _asGc(() async {
      _checkDeletable(st, n);
      final plan = await _plan(_allBut(st, n), only: {st});
      if (plan.error != null) throw ApiError(ErrorCode.internal, plan.error!);
      if (plan.rows[st]?.del.contains(n) != true) {
        // an open push starts from there: it is not touched
        throw ApiError(
          ErrorCode.locked,
          'generation $n is in use by an open push',
          details: {'generation': n},
        );
      }
      return _apply(plan, sweepAll: false);
    });
    events.publish(
      EventType.generationDelete,
      space: id,
      actor: who.name,
      data: {'n': n, 'bytes': r.bytesFreed},
    );
    _refreshUsageSoon(force: true);
    return (deleted: n, bytes: r.bytesFreed);
  }
}

/// Plan of a cleanup: what stays and what would be deleted.
final class _GcPlan {
  /// Per space: generations on disk and those to delete.
  final rows = <SpaceState, ({List<int> ns, List<int> del})>{};

  /// Blobs used by something that stays (generations, open pushes, exports).
  final referenced = <String>{};

  /// Per space: blobs of the generations to delete, with their size.
  final doomed = <SpaceState, Map<String, int>>{};

  String? error;

  /// Bytes freed for [st] (blobs nothing else uses).
  int bytesOf(SpaceState st) {
    var n = 0;
    for (final e in (doomed[st] ?? const {}).entries) {
      if (!referenced.contains(e.key)) n += e.value;
    }
    return n;
  }

  /// Bytes freed overall (a blob counts once).
  int get bytes {
    final seen = <String>{};
    var n = 0;
    for (final d in doomed.values) {
      for (final e in d.entries) {
        if (!referenced.contains(e.key) && seen.add(e.key)) n += e.value;
      }
    }
    return n;
  }
}

/// Generations of a space to keep, given the numbers present.
typedef _KeepFn = Set<int> Function(SpaceState st, List<int> ns);
