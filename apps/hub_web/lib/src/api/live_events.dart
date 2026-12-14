// Live events via SSE with reconnection. The browser retries by itself (with
// Last-Event-ID, since the hub sends `id:`) as long as the connection has
// merely dropped; if it closes it instead (error response, abruptly restarted
// hub) it reopens from here with `?after=<last seq>`, always waiting longer (1
// s, 2 s, 4 s… up to 30 s). Events already seen are discarded.
import 'dart:async';
import 'dart:convert';

import 'package:ms_protocol/ms_protocol.dart';

import 'hub_api.dart';
import 'transport.dart';

/// Waits between attempts, then it stays on the last one.
const liveRetryDelays = [
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 4),
  Duration(seconds: 8),
  Duration(seconds: 15),
  Duration(seconds: 30),
];

/// Stream of [HubEvent] on [transport]: `<base>events/stream`.
Stream<HubEvent> liveEvents(
  HubTransport transport,
  Uri streamUrl, {
  int? after,
  List<Duration> retryDelays = liveRetryDelays,
}) {
  late final _Live live;
  final out = StreamController<HubEvent>(onListen: () => live.open(), onCancel: () => live.stop());
  live = _Live(transport, streamUrl, out, after, retryDelays);
  return out.stream;
}

final class _Live implements EventSourceListener {
  _Live(this.transport, this.url, this.out, this.lastSeq, this.delays);

  final HubTransport transport;
  final Uri url;
  final StreamController<HubEvent> out;
  final List<Duration> delays;

  int? lastSeq;
  EventSourceConnection? _conn;
  Timer? _retry;
  int _failures = 0;
  bool _stopped = false;

  void open() {
    if (_stopped) return;
    final q = {...url.queryParameters, 'after': ?lastSeq?.toString()};
    _conn = transport.openEvents(
      url.replace(queryParameters: q.isEmpty ? null : q),
      this,
      eventTypes: EventType.all,
    );
  }

  void stop() {
    _stopped = true;
    _retry?.cancel();
    _conn?.close();
    _conn = null;
  }

  @override
  void onOpen() => _failures = 0;

  @override
  void onMessage(String? id, String data) {
    if (_stopped) return;
    final HubEvent e;
    try {
      e = HubEvent.fromJson(jsonDecode(data));
    } on FormatException {
      return; // unrecognized event: skipped
    }
    if (lastSeq != null && e.seq <= lastSeq!) return;
    lastSeq = e.seq;
    out.add(e);
  }

  @override
  void onError({required bool closed}) {
    if (_stopped) return;
    out.addError(const HubOffline('events stream interrupted'));
    if (!closed) return; // the browser retries by itself
    _conn?.close();
    _conn = null;
    final d = delays[_failures.clamp(0, delays.length - 1)];
    _failures++;
    _retry?.cancel();
    _retry = Timer(d, open);
  }
}
