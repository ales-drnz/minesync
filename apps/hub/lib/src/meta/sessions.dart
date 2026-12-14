// Play sessions the hub records from the `play` lock, and statistics.
//
// A session starts when a lock with `info.action = play` is taken and ends
// at release (`released`), at a forced takeover (`forced`) or when the lock
// goes stale and nobody renews it any more (`stale`, end = last heartbeat).
// A stale lock renewed by a heartbeat continues the same session. Push-only
// locks are not sessions.
//
// Source: `HubStore.lockListeners`, called synchronously on every lock
// change (acquire, heartbeat, release, force, stale) with the exact reason:
// no timer or heuristic decides how a session ended. On every heartbeat the
// elapsed time (at most 2 x the interval) goes to each name in
// `info.players`. [SessionRecorder.sample] realigns with the lock state only
// on open (session adopted after a restart).
//
// On disk: spaces/<id>/sessions.json, most recent first, at most
// `stats.sessionsKept` entries, the ongoing one first (with its last
// heartbeat, to adopt it after a restart). Written at the start and end of a
// session and at most once a minute in between.
import 'dart:async';
import 'dart:io';

import 'package:ms_protocol/ms_protocol.dart';

import '../events.dart';
import '../jsonfile.dart';
import '../store.dart';

/// The ongoing session of a space.
final class _Live {
  _Live(this.memberId, this.name, this.start, this.lastBeat, [Map<String, int>? players])
    : players = players ?? {};

  final String memberId;
  String name;
  final int start;
  int lastBeat;
  final Map<String, int> players;

  /// The lock is stale: the session counts as ended so, barring a heartbeat.
  bool stale = false;

  bool isOf(LockHolder h) => h.memberId == memberId && h.since == start;

  SessionRecord record({int? end, SessionEnd? ended}) => SessionRecord(
    memberId: memberId,
    name: name,
    start: start,
    end: end ?? (stale ? lastBeat : null),
    ended: ended ?? (stale ? SessionEnd.stale : SessionEnd.ongoing),
    players: Map.of(players),
  );
}

final class _Track {
  _Track(this.space);
  final String space;
  _Live? live;

  /// Ended, most recent first.
  final ended = <SessionRecord>[];
  bool dirty = false;
  int lastWrite = 0;
}

/// Registry of the sessions of all spaces.
final class SessionRecorder {
  SessionRecorder(
    this._store,
    this._events, {
    required int Function() sessionsKept,
    Duration flushEvery = const Duration(minutes: 1),
    void Function(String)? log,
  }) : sessionsKeptOf = sessionsKept,
       _every = flushEvery,
       _log = log ?? ((m) => stderr.writeln(m));

  final HubStore _store;
  final EventLog _events;

  /// How many sessions to keep (`stats.sessionsKept`), read on every use.
  int Function() sessionsKeptOf;
  final Duration _every;
  final void Function(String) _log;
  final _tracks = <String, _Track>{};
  StreamSubscription<HubEvent>? _sub;
  Timer? _timer;
  Future<void> _io = Future.value();

  int get _cap => _store.options.heartbeat.inMilliseconds * 2;
  int get keep {
    final k = sessionsKeptOf();
    return k < 1 ? 1 : k;
  }

  String _path(String space) => '${_store.spacesDir}/$space/sessions.json';

  /// Loads the saved sessions and starts listening.
  Future<void> open() async {
    for (final s in _store.listSpaces()) {
      final t = _tracks[s.id] = _Track(s.id);
      final j = await tryReadJsonFile(_path(s.id));
      if (j is! List<Object?>) continue;
      for (final e in j) {
        try {
          final r = SessionRecord.fromJson(e);
          if (r.ended == SessionEnd.ongoing) {
            // ongoing at shutdown: adopted at the first sampling, or it ends
            // stale at the last heartbeat
            final beat = (e! as Map<String, Object?>)['beat'];
            t.live ??= _Live(
              r.memberId,
              r.name,
              r.start,
              beat is int ? beat : r.start,
              Map.of(r.players),
            );
          } else {
            t.ended.add(r);
          }
        } on Object {
          // unreadable entry: skipped
        }
      }
    }
    _sub = _events.live
        .where((e) => e.type == EventType.spaceDelete && e.space != null)
        .listen((e) => _tracks.remove(e.space));
    _store.lockListeners.add(_onLock);
    sample();
    // heartbeats only mark "to write": saved at most once a minute
    _timer = Timer.periodic(_every, (_) => _flushDirty());
  }

  void _flushDirty() {
    for (final t in _tracks.values) {
      if (t.dirty) _write(t);
    }
  }

  /// Waits until the queued writes are on disk.
  Future<void> flush() => _io;

  /// Stops the sampling and saves.
  Future<void> close() async {
    _timer?.cancel();
    _store.lockListeners.remove(_onLock);
    await _sub?.cancel();
    for (final t in _tracks.values) {
      if (t.dirty) _write(t);
    }
    await _io;
  }

  // ---------------------------------------------------------------- reading

  /// Kept sessions of [space], most recent first (the ongoing one first).
  List<SessionRecord> sessions(String space) {
    final t = _tracks[space];
    if (t == null) return const [];
    final out = [if (t.live != null) t.live!.record(), ...t.ended];
    return out.length > keep ? out.sublist(0, keep) : out;
  }

  /// The last ended session of [space].
  SessionRecord? lastSession(String space) {
    final t = _tracks[space];
    if (t == null) return null;
    if (t.live != null && t.live!.stale) return t.live!.record();
    return t.ended.firstOrNull;
  }

  /// `GET /spaces/{id}/stats`: rankings over the kept sessions.
  SpaceStats stats(String space) {
    final list = sessions(space);
    final now = _store.clock.wallMs();
    final play = <String, int>{};
    final host = <String, int>{};
    final hostName = <String, String>{};
    for (final s in list) {
      s.players.forEach((k, v) => play[k] = (play[k] ?? 0) + v);
      final end = s.end ?? now;
      host[s.memberId] = (host[s.memberId] ?? 0) + (end > s.start ? end - s.start : 0);
      hostName.putIfAbsent(s.memberId, () => s.name); // the most recent name
    }
    List<RankEntry> top(Map<String, int> m, RankEntry Function(String, int) f) {
      final e = m.entries.toList()
        ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
      return [for (final x in e.take(10)) f(x.key, x.value)];
    }

    return SpaceStats(
      kept: keep,
      sessions: list,
      play: top(play, (k, v) => RankEntry(name: k, ms: v)),
      hosting: top(host, (k, v) => RankEntry(name: hostName[k]!, ms: v, memberId: k)),
    );
  }

  // ---------------------------------------------------------------- recording

  void _onLock(LockChange c) {
    final t = _tracks.putIfAbsent(c.space, () => _Track(c.space));
    final h = c.holder;
    final live = t.live;
    final mine = live != null && live.isOf(h);
    switch (c.kind) {
      case LockChangeKind.acquired:
        // taken without forcing: the previous one was stale (or absent). A
        // forced takeover comes after `forced`, which already closed the
        // session.
        if (live != null && !mine) _end(t, SessionEnd.stale, live.lastBeat);
        if (h.info.action == 'play' && t.live == null) _start(t, h);
      case LockChangeKind.renewed:
        if (mine) {
          _beat(t, live, h);
        } else if (h.info.action == 'play') {
          // a push lock turned into a play lock, or never seen (adoption)
          if (live != null) _end(t, SessionEnd.stale, live.lastBeat);
          _start(t, h);
        }
      case LockChangeKind.released:
        if (mine) {
          _end(t, live.stale ? SessionEnd.stale : SessionEnd.released, _store.clock.wallMs());
        }
      case LockChangeKind.forced:
        if (mine) _end(t, live.stale ? SessionEnd.stale : SessionEnd.forced, _store.clock.wallMs());
      case LockChangeKind.stale:
        if (mine && !live.stale) {
          live.stale = true;
          _write(t);
        }
    }
  }

  void _start(_Track t, LockHolder h) {
    t.live = _Live(h.memberId, h.name, h.since, h.lastBeat)..stale = h.stale;
    _write(t);
  }

  void _beat(_Track t, _Live live, LockHolder h) {
    live.name = h.name;
    if (h.lastBeat > live.lastBeat) {
      final d = h.lastBeat - live.lastBeat;
      final add = d > _cap ? _cap : d;
      for (final p in h.info.players) {
        live.players[p] = (live.players[p] ?? 0) + add;
      }
      live.lastBeat = h.lastBeat;
      t.dirty = true;
    }
    if (live.stale && !h.stale) {
      // renewed: it is the same session
      live.stale = false;
      _write(t);
    } else if (t.dirty && _store.clock.wallMs() - t.lastWrite >= 60000) {
      _write(t);
    }
  }

  /// Realigns with the current lock state (on open, and in tests): adopts
  /// the ongoing session, closes those whose lock is gone, marks the stale
  /// ones. Only [_onLock] counts heartbeats.
  void sample() {
    final seen = <String>{};
    for (final s in _store.listSpaces()) {
      seen.add(s.id);
      final t = _tracks.putIfAbsent(s.id, () => _Track(s.id));
      final h = s.lock;
      final live = t.live;
      if (live != null && h != null && live.isOf(h)) {
        if (h.stale && !live.stale) {
          live.stale = true;
          _write(t);
        }
        continue;
      }
      // the session's lock is gone (shut down during a restart)
      if (live != null) _end(t, SessionEnd.stale, live.lastBeat);
      if (h != null && h.info.action == 'play') {
        // a stale session is already saved as ended: if its lock is still
        // there it is resumed, instead of counting it a second time
        final r = t.ended.firstOrNull;
        if (r != null &&
            r.ended == SessionEnd.stale &&
            r.memberId == h.memberId &&
            r.start == h.since) {
          t.ended.removeAt(0);
          t.live = _Live(r.memberId, r.name, r.start, r.end ?? r.start, Map.of(r.players))
            ..stale = h.stale;
          _write(t);
        } else {
          _start(t, h);
        }
      }
    }
    _tracks.removeWhere((id, _) => !seen.contains(id));
  }

  void _end(_Track t, SessionEnd how, int end) {
    final l = t.live;
    if (l == null) return;
    t.live = null;
    final e = how == SessionEnd.stale ? l.lastBeat : end;
    t.ended.insert(0, l.record(end: e < l.start ? l.start : e, ended: how));
    if (t.ended.length > keep) t.ended.removeRange(keep, t.ended.length);
    _write(t);
  }

  void _write(_Track t) {
    t.dirty = false;
    t.lastWrite = _store.clock.wallMs();
    final live = t.live;
    final body = [
      if (live != null) {...live.record().toJson(), if (!live.stale) 'beat': live.lastBeat},
      ...[for (final r in t.ended) r.toJson()],
    ];
    if (body.length > keep) body.removeRange(keep, body.length);
    final space = t.space;
    _io = _io.then((_) async {
      // the space may have been deleted in the meantime
      if (!_tracks.containsKey(space) || !Directory('${_store.spacesDir}/$space').existsSync()) {
        return;
      }
      try {
        await writeJsonAtomic(_path(space), body);
      } on Object catch (e) {
        // also errors other than FileSystemException: a lost write must not
        // bring the hub down; it is rewritten at the next change
        t.dirty = true;
        _log('hub: sessions of $space not written: $e');
      }
    });
  }
}
