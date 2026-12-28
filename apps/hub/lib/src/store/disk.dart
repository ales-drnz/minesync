part of '../store.dart';

/// Free space of the volume and space used by the data.
extension StoreDisk on HubStore {
  // ---------------------------------------------------------------- disk

  DiskInfo diskInfo() {
    final u = disk(root);
    if (u == null) return const DiskInfo(free: -1, total: -1, minFree: 0);
    return DiskInfo(free: u.free, total: u.total, minFree: minFreeFor(u.total));
  }

  /// Effective threshold: MINESYNC_MIN_FREE if set, otherwise «Admin › History and disk».
  int minFreeFor(int total) => options.minFreeOverride ?? settings.disk.thresholdFor(total);

  /// Throws `disk_full` if the free space is below the threshold. At most one
  /// `disk` `full` event per hour; below twice the threshold, one `warn` at
  /// most every 6 hours.
  void checkDisk() {
    final u = disk(root);
    if (u == null) return;
    final min = minFreeFor(u.total);
    if (u.free >= min) {
      _warnDisk(u, min);
      return;
    }
    final now = clock.monoMs();
    if (now - _lastDiskFull >= const Duration(hours: 1).inMilliseconds) {
      _lastDiskFull = now;
      events.publish(
        EventType.disk,
        data: {'free': u.free, 'total': u.total, 'minFree': min, 'level': 'full'},
      );
    }
    throw ApiError(
      ErrorCode.diskFull,
      'hub storage is full: ${u.free} bytes free, at least $min required',
      details: {'free': u.free, 'minFree': min},
    );
  }

  void _warnDisk(DiskUsage u, int min) {
    if (u.free >= 2 * min) return;
    final now = clock.monoMs();
    if (now - _lastDiskWarn < const Duration(hours: 6).inMilliseconds) return;
    _lastDiskWarn = now;
    events.publish(
      EventType.disk,
      data: {'free': u.free, 'total': u.total, 'minFree': min, 'level': 'warn'},
    );
  }

  /// Periodic space check (only the warning, no refusals).
  void diskTick() {
    final u = disk(root);
    if (u == null) return;
    final min = minFreeFor(u.total);
    if (u.free >= min) _warnDisk(u, min);
  }

  // ---------------------------------------------------------------- disk usage

  HubUsage _emptyUsage() =>
      HubUsage(disk: diskInfo(), blobs: 0, dl: 0, spaces: const {}, computedAt: 0);

  void _refreshUsageSoon({bool force = false}) {
    if (!force && clock.monoMs() - _usageAt < options.usageEvery.inMilliseconds) return;
    unawaited(_computeUsage().then((_) {}, onError: (Object e) => _log('hub: disk usage: $e')));
  }

  /// `GET /usage`: the last computation (with the disk refreshed); if there
  /// is none yet, it computes it now.
  Future<HubUsage> usage() async {
    final u = _usage ?? await _computeUsage();
    return HubUsage(
      disk: diskInfo(),
      blobs: u.blobs,
      dl: u.dl,
      spaces: u.spaces,
      computedAt: u.computedAt,
    );
  }

  Future<HubUsage> _computeUsage() {
    final running = _usageRunning;
    if (running != null) return running;
    final f = _doComputeUsage();
    _usageRunning = f;
    return f.whenComplete(() => _usageRunning = null);
  }

  Future<HubUsage> _doComputeUsage() async {
    _usageAt = clock.monoMs();
    final sizes = <String, Map<String, int>>{};
    final info = <String, ({int gens, int? oldest, int logical})>{};
    for (final st in _spaces.values.toList()) {
      final mine = <String, int>{};
      var logical = 0;
      for (final n in st.summaries.keys.toList()) {
        if (st.deleted) break;
        try {
          final m = (await _gen(st, n)).gen.manifest;
          logical += m.totalSize;
          for (final e in m.files.values) {
            final chunks = e.chunks;
            if (chunks == null) {
              mine[e.h] = e.size;
            } else {
              for (final c in chunks) {
                mine[c.h] = c.size;
              }
            }
          }
        } catch (_) {
          // unreadable: the GC reports it, here it is skipped
        }
        await Future<void>.delayed(Duration.zero);
      }
      if (st.deleted) continue;
      sizes[st.id] = mine;
      info[st.id] = (
        gens: st.summaries.length,
        oldest: st.summaries.isEmpty ? null : st.summaries.firstKey(),
        logical: logical,
      );
    }
    var onDisk = 0;
    var i = 0;
    for (final h in await blobs.list()) {
      onDisk += blobs.storedLength(h); // 0 if deleted in the meantime
      if (++i % 500 == 0) await Future<void>.delayed(Duration.zero);
    }
    final now = clock.wallMs();
    final spaces = <String, SpaceUsage>{};
    for (final e in sizes.entries) {
      var referenced = 0, exclusive = 0;
      for (final b in e.value.entries) {
        referenced += b.value;
        if (!sizes.entries.any((o) => o.key != e.key && o.value.containsKey(b.key))) {
          exclusive += b.value;
        }
      }
      final inf = info[e.key]!;
      spaces[e.key] = SpaceUsage(
        generations: inf.gens,
        oldest: inf.oldest,
        logical: inf.logical,
        referenced: referenced,
        exclusive: exclusive,
        computedAt: now,
      );
    }
    var dl = 0;
    try {
      dl = await extras.dlBytes();
    } catch (_) {
      // /dl not readable: 0
    }
    final u = HubUsage(disk: diskInfo(), blobs: onDisk, dl: dl, spaces: spaces, computedAt: now);
    _usage = u;
    return u;
  }
}
