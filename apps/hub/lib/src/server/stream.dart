part of '../server.dart';

/// The live event stream (SSE).
extension HubStream on Hub {
  Future<void> _stream(HttpRequest req) async {
    final res = req.response;
    final last = req.headers.value('Last-Event-ID');
    final after = (last == null ? null : int.tryParse(last.trim())) ?? _intParam(req, 'after');
    res
      ..bufferOutput = false
      ..statusCode = 200
      ..headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8')
      ..headers.set('X-Accel-Buffering', 'no');
    res.write(': hello\n\n');
    // the backlog events and then the new ones, in the same turn: nobody
    // can slip in between
    if (after != null) {
      for (final e in events.after(after, limit: 1 << 30)) {
        res.write(_frame(e));
      }
    }
    final sub = events.live.listen((e) {
      try {
        res.write(_frame(e));
      } catch (_) {
        // client gone: done removes it
      }
    });
    _sse.add(res);
    await req.drain<void>();
    await res.flush();
    await res.done.catchError((Object _) => null);
    await sub.cancel();
    _sse.remove(res);
  }

  void _broadcast(String s) {
    for (final r in _sse.toList()) {
      try {
        r.write(s);
      } catch (_) {
        _sse.remove(r);
      }
    }
  }

  /// Connected SSE clients (tests and diagnostics).
  int get sseClients => _sse.length;
}

String _frame(HubEvent e) => 'id: ${e.seq}\nevent: ${e.type}\ndata: ${jsonEncode(e.toJson())}\n\n';
