// Test of the hosting player's game port (`sessions.portTest`).
//
// For a live `play` lock the hub opens a TCP connection to the address it
// sees on the host's socket (LockState.ip) and the published port
// (info.port, 25565 if missing): 3 s timeout, one probe every 10 s while
// `pending`, for at most 3 minutes from taking the lock or from a change of
// port (or address). The first success gives `reachable`, an expired window
// `blocked`; switched off or push-only lock `off`. The target never comes
// from the request (no SSRF): POST .../lock/port-check only restarts the
// window.
//
// The service does not touch the store: it reads the locks from
// [PortChecker.locks] on every round and writes the outcome to
// LockState.portCheck, which ends up in the LockHolder.
import 'dart:async';
import 'dart:io';

import 'package:ms_protocol/ms_protocol.dart';

import 'clock.dart';
import 'state.dart';

/// Opens a TCP connection to [host]:[port] within [timeout]: true if it
/// succeeds. Injectable in tests.
typedef PortConnector = Future<bool> Function(String host, int port, Duration timeout);

/// A real TCP connection, closed immediately.
Future<bool> tcpConnect(String host, int port, Duration timeout) async {
  try {
    final s = await Socket.connect(host, port, timeout: timeout);
    s.destroy();
    return true;
  } on Object {
    return false;
  }
}

/// Minecraft port when the lock does not publish one.
const defaultGamePort = 25565;

final class _Probe {
  _Probe(this.lock, this.ip, this.port, this.start);

  final LockState lock;
  final String? ip;
  final int port;

  /// Start of the window (monotonic time).
  final int start;

  /// Next probe (monotonic time).
  late int next = start;
  bool inFlight = false;
}

/// The port test of all spaces.
final class PortChecker {
  PortChecker({
    required this.clock,
    required this.locks,
    required this.lockTtl,
    required this.publish,
    bool Function(String spaceId)? enabled,
    PortConnector? connect,
    this.timeout = const Duration(seconds: 3),
    this.interval = const Duration(seconds: 10),
    this.window = const Duration(minutes: 3),
    this.rateLimit = const Duration(seconds: 10),
  }) : enabled = enabled ?? ((_) => true),
       connect = connect ?? tcpConnect;

  final Clock clock;

  /// The locks in memory per space (live or expired).
  final Iterable<(String, LockState)> Function() locks;
  final Duration lockTtl;

  /// The effective `sessions.portTest` of the space (override included).
  final bool Function(String spaceId) enabled;
  final PortConnector connect;

  /// Publishes the `port` event (`{state, port}`) of a space.
  final void Function(String spaceId, Map<String, Object?> data) publish;

  final Duration timeout;
  final Duration interval;
  final Duration window;

  /// Minimum distance between two window restarts for POST port-check.
  final Duration rateLimit;

  final _probes = <String, _Probe>{};

  /// Last window restart per space (monotonic time), also when the lock
  /// changes: the limit applies to the space.
  final _lastStart = <String, int>{};
  Timer? _timer;
  bool _closed = false;

  /// Runs one round every [every] until [close] is called.
  void start({Duration every = const Duration(seconds: 1)}) {
    _timer ??= Timer.periodic(every, (_) => tick().ignore());
  }

  Future<void> close() async {
    _closed = true;
    _timer?.cancel();
    _timer = null;
  }

  int get _now => clock.monoMs();

  static bool _isPlay(LockState l) => l.info.action == 'play';

  PortCheck _set(LockState l, PortState s, int port, {bool stamp = false}) =>
      l.portCheck = PortCheck(state: s, port: port, checkedAt: stamp ? clock.wallMs() : null);

  _Probe _begin(String id, LockState l, int port) {
    final p = _Probe(l, l.ip, port, _now);
    _probes[id] = p;
    _lastStart[id] = p.start;
    _set(l, PortState.pending, port);
    return p;
  }

  /// One round: aligns the state with the locks and launches the due probes.
  /// The Future completes when the probes launched in this round are done.
  Future<void> tick() async {
    if (_closed) return;
    final seen = <String>{};
    final running = <Future<void>>[];
    for (final (id, l) in locks()) {
      seen.add(id);
      final port = l.info.port ?? defaultGamePort;
      if (!_isPlay(l) || !enabled(id)) {
        _probes.remove(id);
        if (l.portCheck?.state != PortState.off) {
          l.portCheck = const PortCheck(state: PortState.off);
        }
        continue;
      }
      // server starting or restarting after a crash: the window begins when
      // it is listening (an old client does not say so: probe at once)
      if (l.info.ready == false) {
        _probes.remove(id);
        if (l.portCheck?.state != PortState.pending) {
          l.portCheck = PortCheck(state: PortState.pending, port: port);
        }
        continue;
      }
      var p = _probes[id];
      // new lock, port or address changed: the window restarts
      if (p == null || !identical(p.lock, l) || p.port != port || p.ip != l.ip) {
        p = _begin(id, l, port);
      }
      if (l.portCheck?.state != PortState.pending || p.inFlight) continue;
      // expired lock: no probe until it is live again
      if (l.isStale(clock, lockTtl)) continue;
      if (_now - p.start >= window.inMilliseconds) {
        _finish(id, p, PortState.blocked);
        continue;
      }
      if (_now < p.next) continue;
      running.add(_probe(id, p));
    }
    _probes.removeWhere((id, _) => !seen.contains(id));
    _lastStart.removeWhere((id, _) => !seen.contains(id));
    await Future.wait(running);
  }

  Future<void> _probe(String id, _Probe p) async {
    p.inFlight = true;
    final began = _now;
    var ok = false;
    try {
      final ip = p.ip;
      if (ip != null) {
        ok = await connect(
          ip,
          p.port,
          timeout,
        ).timeout(timeout + const Duration(seconds: 1), onTimeout: () => false);
      }
    } on Object {
      ok = false;
    } finally {
      p.inFlight = false;
    }
    // the lock changed while probing: the outcome no longer applies
    if (_closed || !identical(_probes[id], p)) return;
    if (ok) {
      _finish(id, p, PortState.reachable);
    } else {
      p.next = began + interval.inMilliseconds;
    }
  }

  void _finish(String id, _Probe p, PortState s) {
    _set(p.lock, s, p.port, stamp: true);
    publish(id, {'state': s.name, 'port': p.port});
  }

  /// `POST /spaces/{id}/lock/port-check`: restarts the window of the live
  /// `play` lock of [spaceId]. `not_locked` without one, `feature_off` with
  /// the test switched off, `rate_limited` within [rateLimit] of the last
  /// restart.
  PortCheck restart(String spaceId) {
    LockState? l;
    for (final (id, x) in locks()) {
      if (id == spaceId) l = x;
    }
    if (l == null || l.isStale(clock, lockTtl) || !_isPlay(l)) {
      throw const ApiError(ErrorCode.notLocked, 'the port test needs a live play lock');
    }
    if (!enabled(spaceId)) {
      throw const ApiError(ErrorCode.featureOff, 'the port test is switched off');
    }
    final last = _lastStart[spaceId];
    if (last != null && _now - last < rateLimit.inMilliseconds) {
      final retry = rateLimit.inMilliseconds - (_now - last);
      throw ApiError(
        ErrorCode.rateLimited,
        'port test restarted too recently',
        details: {'retryMs': retry},
      );
    }
    final p = _begin(spaceId, l, l.info.port ?? defaultGamePort);
    return p.lock.portCheck!;
  }

  /// Current state of the test of [spaceId] (null without a lock or before
  /// the first round).
  PortCheck? stateOf(String spaceId) {
    for (final (id, l) in locks()) {
      if (id == spaceId) return l.portCheck;
    }
    return null;
  }
}
