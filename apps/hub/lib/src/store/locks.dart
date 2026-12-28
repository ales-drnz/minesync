part of '../store.dart';

/// The lock of each space.
extension StoreLocks on HubStore {
  ApiError _lockedBy(SpaceState st, LockState l) => ApiError(
    ErrorCode.locked,
    'space ${st.id} is locked by ${l.name}',
    details: {'lock': _holder(st, l).toJson()},
  );

  Future<void> _persistLock(SpaceState st) => st.lockIo.run(() async {
    if (st.deleted) return;
    final l = st.lock;
    final path = '${st.dir}/lock.json';
    if (l != null) {
      await writeJsonAtomic(path, l.toJson(), mode: 0x180);
    } else {
      try {
        await File(path).delete();
        await fsyncDir(st.dir);
      } on FileSystemException {
        // already gone
      }
    }
  });

  int _duration(LockState l) => max(0, clock.wallMs() - l.since);

  /// Takes the lock. Throws `locked` if another holds it alive (or the same
  /// member without force), `forbidden` if forcing another's live lock
  /// without being an admin, `disk_full` when the disk is full.
  ///
  /// Runs under the space mutex: a commit or restore that has already
  /// checked the lock finishes moving the head before another takes it, so
  /// whoever takes it always starts from the right head. With [expect]
  /// (forcing) it takes the lock only if it is still the one indicated.
  Future<(LockGrant, LockHolder)> acquire(
    Identity who, {
    required bool admin,
    required String id,
    required LockInfo info,
    bool force = false,
    LockExpect? expect,
    String? ip,
  }) {
    final st = _space(id);
    return st.mutex.run(() async {
      _space(id);
      return _acquire(st, who, admin: admin, info: info, force: force, expect: expect, ip: ip);
    });
  }

  Future<(LockGrant, LockHolder)> _acquire(
    SpaceState st,
    Identity who, {
    required bool admin,
    required LockInfo info,
    required bool force,
    required LockExpect? expect,
    required String? ip,
  }) async {
    final id = st.id;
    checkDisk();
    final prev = st.lock;
    if (force && expect != null && prev != null && !expect.matches(prev)) {
      throw _lockedBy(st, prev);
    }
    final live = prev != null && !prev.isStale(clock, options.lockTtl);
    if (live) {
      if (!force) throw _lockedBy(st, prev);
      if (prev.memberId != who.id && !admin) {
        throw const ApiError(ErrorCode.forbidden, 'only an admin can take over a live lock');
      }
    }
    final l = LockState(
      token: _randomId(32),
      memberId: who.id,
      name: who.name,
      since: clock.wallMs(),
      lastBeat: clock.wallMs(),
      lastBeatMono: clock.monoMs(),
      info: info,
      ip: ip,
    );
    st.lock = l;
    try {
      await _persistLock(st);
    } catch (_) {
      // the client does not receive the token: the lock must not stay in memory
      if (identical(st.lock, l)) st.lock = prev;
      rethrow;
    }
    if (live) {
      events.publish(
        EventType.force,
        space: id,
        actor: who.name,
        data: {'from': prev.name, if (prev.isPlay) 'durationMs': _duration(prev)},
      );
      _lockChanged(LockChange(id, LockChangeKind.forced, _holder(st, prev)));
    } else {
      events.publish(
        EventType.lock,
        space: id,
        actor: who.name,
        data: {if (info.action != null) 'action': info.action, 'tookOver': ?prev?.name},
      );
    }
    final h = _holder(st, l);
    _lockChanged(LockChange(id, LockChangeKind.acquired, h));
    return (
      LockGrant(
        token: l.token,
        ttlMs: options.lockTtl.inMilliseconds,
        heartbeatMs: options.heartbeat.inMilliseconds,
      ),
      h,
    );
  }

  /// Renews the lock and updates `info`. `space_gone` if the space was
  /// deleted, `lock_lost` if the token is no longer the lock's.
  Future<LockHolder> heartbeat(
    Identity who,
    String id,
    String token,
    LockInfo? info, {
    String? ip,
  }) async {
    final st = _space(id);
    final l = st.lock;
    if (l == null || l.token != token) {
      throw const ApiError(ErrorCode.lockLost, 'the lock is no longer held by this session');
    }
    final wasStale = l.staleNotified;
    l
      ..beat(clock)
      ..name = who.name;
    // back after a silence: lock.json must no longer say it is expired
    var changed =
        wasStale || info != null && jsonEncode(info.toJson()) != jsonEncode(l.info.toJson());
    if (info != null) l.info = info;
    // the host may change address (ZeroTier network reconnected)
    if (ip != null && ip != l.ip) {
      l.ip = ip;
      changed = true;
    }
    if (changed) {
      await _persistLock(st);
      // during the write another may have taken the lock (forced takeover)
      if (!identical(st.lock, l)) {
        throw const ApiError(ErrorCode.lockLost, 'the lock is no longer held by this session');
      }
    }
    final h = _holder(st, l);
    _lockChanged(LockChange(id, LockChangeKind.renewed, h));
    return h;
  }

  /// Releases the lock with one's own token, or with [force]: anyone can
  /// remove an expired lock, only an admin a live one.
  Future<void> release(
    Identity who, {
    required bool admin,
    required String id,
    String? token,
    bool force = false,
    LockExpect? expect,
  }) async {
    final st = _space(id);
    final l = st.lock;
    if (l == null) return;
    var forced = false;
    if (token == null || token != l.token) {
      if (!force) {
        throw const ApiError(ErrorCode.lockLost, 'the lock is no longer held by this session');
      }
      // the lock is no longer the one the user confirmed: another took it in
      // the meantime, and that one is not removed blindly
      if (expect != null && !expect.matches(l)) throw _lockedBy(st, l);
      if (!l.isStale(clock, options.lockTtl) && !admin) {
        throw const ApiError(ErrorCode.forbidden, 'only an admin can release a live lock');
      }
      forced = true;
    }
    final h = _holder(st, l);
    st.lock = null;
    await _persistLock(st);
    events.publish(
      forced ? EventType.force : EventType.unlock,
      space: id,
      actor: who.name,
      data: {
        if (forced) 'from': l.name,
        if (forced) 'released': true,
        if (l.isPlay) 'durationMs': _duration(l),
        // lock for a load: the activity does not show it as a game
        if (!l.isPlay && l.info.action != null) 'action': l.info.action,
      },
    );
    _lockChanged(LockChange(id, forced ? LockChangeKind.forced : LockChangeKind.released, h));
  }

  LockHolder? lockSnapshot(String id) {
    final st = _spaces[id];
    final l = st?.lock;
    return st == null || l == null ? null : _holder(st, l);
  }

  /// Publishes `stale` once for each lock that has just gone past the TTL
  /// (runs every 5 seconds; a later heartbeat resets it).
  void checkStaleLocks() {
    for (final st in _spaces.values.toList()) {
      final l = st.lock;
      if (l == null || l.staleNotified || !l.isStale(clock, options.lockTtl)) continue;
      l.staleNotified = true;
      // restarting the hub must neither make it live again nor announce it again
      unawaited(
        _persistLock(st).catchError((Object e) => _log('hub: ${st.id}: lock.json not written: $e')),
      );
      events.publish(
        EventType.stale,
        space: st.id,
        data: {'holder': l.name, 'lastBeat': l.lastBeat},
      );
      _lockChanged(LockChange(st.id, LockChangeKind.stale, _holder(st, l)));
    }
  }

  /// The in-memory locks per space, for the port check.
  Iterable<(String, LockState)> lockStates() => [
    for (final s in _spaces.values)
      if (!s.deleted && s.lock != null) (s.id, s.lock!),
  ];

  /// In-memory state of a space, without mutex (DNS); null if it does not
  /// exist.
  SpaceState? peekSpace(String id) => _spaces[id]?.deleted == false ? _spaces[id] : null;
}

/// Precondition of a forced action: the lock the user saw in the
/// confirmation (who holds it and since when).
final class LockExpect {
  const LockExpect(this.memberId, this.since);

  /// `expect` of a request body, or null if missing.
  static LockExpect? fromJson(Object? j) {
    if (j == null) return null;
    if (j is! Map || j['memberId'] is! String || j['since'] is! int) {
      throw const ApiError(ErrorCode.badRequest, 'expect: expected {memberId, since}');
    }
    return LockExpect(j['memberId'] as String, j['since'] as int);
  }

  final String memberId;
  final int since;

  bool matches(LockState l) => l.memberId == memberId && l.since == since;
}
