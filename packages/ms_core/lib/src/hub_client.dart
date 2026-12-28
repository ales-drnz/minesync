// HTTP client of the hub's v1 API. Every request carries the X-MineSync
// header; hub errors become ApiError, network ones HubUnreachable, stalled
// transfers TransferStalled.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ms_protocol/ms_protocol.dart';

import 'compress.dart';
import 'windows_retry.dart';

/// The hub does not answer (network, DNS, connection refused, timeout).
final class HubUnreachable implements Exception {
  const HubUnreachable(this.cause);
  final Object cause;
  @override
  String toString() => 'HubUnreachable: $cause';
}

/// A transfer no longer progresses: interrupted by the watchdog.
final class TransferStalled implements Exception {
  const TransferStalled(this.what);
  final String what;
  @override
  String toString() => 'TransferStalled: $what';
}

/// Hub client.
final class HubClient {
  HubClient(
    Uri base, {
    HttpClient? http,
    this.idleTimeout = const Duration(seconds: 30),
    this.userAgent = 'minesync/$minesyncVersion',
  }) : base = base.replace(path: base.path.endsWith('/') ? base.path : '${base.path}/'),
       _http = http ?? (HttpClient()..connectionTimeout = const Duration(seconds: 10));

  final Uri base;
  final HttpClient _http;

  /// With no incoming or outgoing byte for this long, the transfer is
  /// considered stalled.
  final Duration idleTimeout;
  final String userAgent;

  Uri _u(String path, [Map<String, String>? query]) {
    final p = base.resolve('api/v1/$path');
    return query == null || query.isEmpty ? p : p.replace(queryParameters: query);
  }

  void close({bool force = false}) => _http.close(force: force);

  // --- JSON calls -------------------------------------------------------------

  Future<HubInfo> hub() async => HubInfo.fromJson(await _json('GET', 'hub'));

  Future<List<SpaceSummary>> spaces() async {
    final j = await _json('GET', 'spaces') as Map<String, Object?>;
    return [for (final s in j['spaces'] as List<Object?>) SpaceSummary.fromJson(s)];
  }

  Future<SpaceDetails> space(String id) async =>
      SpaceDetails.fromJson(await _json('GET', 'spaces/${_seg(id)}'));

  Future<SpaceSummary> createSpace(String name, Profile profile) async => SpaceSummary.fromJson(
    await _json('POST', 'spaces', body: {'name': name, 'profile': profile.name}),
  );

  /// Generation [n], or the head if null.
  Future<Generation> generation(String id, {int? n}) async =>
      Generation.fromJson(await _json('GET', 'spaces/${_seg(id)}/generations/${n ?? 'head'}'));

  Future<List<GenerationSummary>> generations(String id, {int? before, int? limit}) async {
    final j =
        await _json(
              'GET',
              'spaces/${_seg(id)}/generations',
              query: {'before': ?before?.toString(), 'limit': ?limit?.toString()},
            )
            as Map<String, Object?>;
    return [for (final g in j['generations'] as List<Object?>) GenerationSummary.fromJson(g)];
  }

  /// Creates a new head equal to generation [n] (admin only, with the lock
  /// free or one's own). Nothing is lost: the old head stays in the history.
  Future<GenerationSummary> restore(String id, int n, {String message = ''}) async =>
      GenerationSummary.fromJson(
        await _json(
          'POST',
          'spaces/${_seg(id)}/restore',
          body: {'generation': n, if (message.isNotEmpty) 'message': message},
        ),
      );

  Future<LockGrant> acquireLock(String id, LockInfo info, {bool force = false}) async =>
      LockGrant.fromJson(
        await _json(
          'POST',
          'spaces/${_seg(id)}/lock',
          body: {'info': info.toJson(), if (force) 'force': true},
        ),
      );

  Future<void> heartbeat(String id, String token, LockInfo info) => _json(
    'POST',
    'spaces/${_seg(id)}/lock/heartbeat',
    body: {'token': token, 'info': info.toJson()},
  );

  Future<void> releaseLock(String id, String token) =>
      _json('DELETE', 'spaces/${_seg(id)}/lock', body: {'token': token});

  /// Frees someone else's lock without taking it: anyone if it does not
  /// answer, only an admin if it is alive. A single `force` event remains on
  /// the hub. With [expect] (the holder shown in the confirmation) the hub
  /// removes it only if it is still that one: if someone else took it in the
  /// meantime it answers `locked`.
  Future<void> forceReleaseLock(String id, {LockHolder? expect}) => _json(
    'DELETE',
    'spaces/${_seg(id)}/lock',
    body: {'force': true, if (expect != null) 'expect': expect.expectJson()},
  );

  /// Start of a push. The body (which contains the manifest) must be
  /// compressed.
  Future<PushStarted> beginPush(String id, PushBegin push) async => PushStarted.fromJson(
    await _json('POST', 'spaces/${_seg(id)}/pushes', body: push.toJson(), gzipBody: true),
  );

  Future<GenerationSummary> commitPush(String pushId) async =>
      GenerationSummary.fromJson(await _json('POST', 'pushes/${_seg(pushId)}/commit'));

  Future<void> abortPush(String pushId) => _json('DELETE', 'pushes/${_seg(pushId)}');

  Future<List<HubEvent>> events({int? after}) async => (await eventsAfter(after ?? 0)).events;

  /// Events with seq > [after], oldest first, filterable by space and type.
  Future<EventPage> eventsAfter(
    int after, {
    int? limit,
    String? space,
    List<String>? types,
  }) async => EventPage.fromJson(
    await _json(
      'GET',
      'events',
      query: {if (after > 0) 'after': '$after', ..._eventFilters(limit, space, types)},
    ),
  );

  /// Events older than [before], **most recent first** (also those already
  /// out of the hub's memory, read from disk): to browse the activity
  /// backwards.
  Future<EventPage> eventsBefore(
    int before, {
    int? limit,
    String? space,
    List<String>? types,
  }) async => EventPage.fromJson(
    await _json(
      'GET',
      'events',
      query: {'before': '$before', ..._eventFilters(limit, space, types)},
    ),
  );

  static Map<String, String> _eventFilters(int? limit, String? space, List<String>? types) => {
    'limit': ?limit?.toString(),
    'space': ?space,
    if (types != null && types.isNotEmpty) 'types': types.join(','),
  };

  // --- lock, history, cleanup, world ------------------------------------------

  /// Restarts the game lock's port probe. 409 `not_locked` without a live
  /// game lock, 409 `feature_off` with the probe switched off, 429
  /// `rate_limited` within 10 s of the last start.
  Future<PortCheck> portCheck(String id) async =>
      PortCheck.fromJson(await _json('POST', 'spaces/${_seg(id)}/lock/port-check'));

  /// Cleanup preview (admin): with [keep] it keeps the last N generations of
  /// every space, with [history] it tries unsaved rules, with neither it
  /// applies the current rules. With [space] it concerns only that space.
  /// Changes nothing.
  Future<GcPreview> gcPreview({int? keep, HistorySettings? history, String? space}) async =>
      GcPreview.fromJson(
        await _json(
          'POST',
          space == null ? 'gc/preview' : 'spaces/${_seg(space)}/gc/preview',
          body: {'keep': ?keep, if (history != null) 'history': history.toJson()},
        ),
      );

  /// Cleanup now (admin), with the same rules as [gcPreview].
  Future<GcReport> gc({int? keep, String? space}) async => GcReport.fromJson(
    await _json('POST', space == null ? 'gc' : 'spaces/${_seg(space)}/gc', body: {'keep': ?keep}),
  );

  /// Space used on the hub, per space.
  Future<HubUsage> usage() async => HubUsage.fromJson(await _json('GET', 'usage'));

  /// level.dat, server.properties and world summary of the HEAD.
  Future<WorldInfo> world(String id) async =>
      WorldInfo.fromJson(await _json('GET', 'spaces/${_seg(id)}/world'));

  Future<PlayerList> players(String id) async =>
      PlayerList.fromJson(await _json('GET', 'spaces/${_seg(id)}/players'));

  Future<ModList> mods(String id) async =>
      ModList.fromJson(await _json('GET', 'spaces/${_seg(id)}/mods'));

  /// Sessions and leaderboards.
  Future<SpaceStats> stats(String id) async =>
      SpaceStats.fromJson(await _json('GET', 'spaces/${_seg(id)}/stats'));

  /// What generation [n] changes compared to the previous one; at most
  /// [limit] rows per group (hub default: [diffDefaultLimit]).
  Future<GenerationChanges> diff(String id, int n, {int? limit}) async =>
      GenerationChanges.fromJson(
        await _json(
          'GET',
          'spaces/${_seg(id)}/generations/$n/diff',
          query: {'limit': ?limit?.toString()},
        ),
      );

  /// New head equal to the current one with a single file taken from an
  /// earlier generation (admin, no live lock).
  Future<GenerationSummary> restoreFile(String id, RestoreFileRequest r) async =>
      GenerationSummary.fromJson(
        await _json('POST', 'spaces/${_seg(id)}/restore-file', body: r.toJson()),
      );

  /// Bytes that would be freed by deleting generation [n] (admin).
  Future<int> freedBy(String id, int n) async {
    final j = await _json('GET', 'spaces/${_seg(id)}/generations/$n/freed') as Map<String, Object?>;
    return j['bytes'] as int? ?? 0;
  }

  /// Deletes generation [n], not the head (admin, irreversible).
  Future<({int deleted, int bytes})> deleteGeneration(String id, int n) async {
    final j = await _json('DELETE', 'spaces/${_seg(id)}/generations/$n') as Map<String, Object?>;
    return (deleted: j['deleted'] as int? ?? n, bytes: j['bytes'] as int? ?? 0);
  }

  /// Downloads generation [n] (the head if null) as a ZIP into the file
  /// [path]. The file appears only complete: it is written to
  /// `<path>.part` and renamed at the end; on an error the partial is
  /// deleted. [onProgress] receives the bytes arrived and the total (if the
  /// hub says it). Returns the bytes written.
  Future<int> exportZip(
    String id,
    String path, {
    int? n,
    void Function(int received, int? total)? onProgress,
    Future<Object>? abort,
  }) async {
    final what = 'zip $id';
    final req = await _open('GET', _u('spaces/${_seg(id)}/generations/${n ?? 'head'}/zip'));
    final watch = _Watchdog(idleTimeout, () => req.abort(TransferStalled(what)));
    Object? aborted;
    final detach = _onAbort(abort, (reason) {
      aborted = reason;
      req.abort(reason);
    });
    final part = File('$path.part');
    IOSink? out;
    var done = false;
    try {
      final res = await _close(req);
      watch.kick();
      if (res.statusCode != 200) await _drainOrThrow(res);
      watch.stop();
      final total = res.contentLength >= 0 ? res.contentLength : null;
      final sink = out = part.openWrite();
      var got = 0;
      await for (final b in _idle(res, what)) {
        sink.add(b);
        got += b.length;
        onProgress?.call(got, total);
      }
      out = null;
      await sink.close();
      if (total != null && got != total) {
        throw HubUnreachable('incomplete ZIP: $got of $total bytes');
      }
      await renameRetrying(part, path);
      done = true;
      return got;
    } on FileSystemException {
      // local disk (full, permissions): not the hub's fault
      rethrow;
    } on IOException catch (e) {
      if (aborted != null) throw aborted!;
      throw watch.fired ? TransferStalled(what) : HubUnreachable(e);
    } finally {
      watch.stop();
      if (!done) {
        try {
          await out?.close();
        } on Object {
          // the partial is deleted anyway
        }
        try {
          if (part.existsSync()) part.deleteSync();
        } on FileSystemException {
          // nothing to be done
        }
      }
      detach();
    }
  }

  /// Real-time events (Server-Sent Events). The stream ends when the
  /// connection drops: whoever uses it reconnects passing the last `seq`
  /// seen in [after]. A keep-alive from the hub arrives at least every 15 s,
  /// so a silence longer than [idleTimeout] closes the stream.
  Stream<HubEvent> eventStream({int? after}) {
    late final StreamController<HubEvent> out;
    StreamSubscription<String>? sub;
    out = StreamController<HubEvent>(
      onListen: () async {
        try {
          final req = await _open('GET', _u('events/stream'));
          req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
          if (after != null) req.headers.set('Last-Event-ID', '$after');
          final res = await _close(req);
          if (res.statusCode >= 400) {
            await _drainOrThrow(res);
            return;
          }
          if (out.isClosed) {
            res.detachSocket().then((s) => s.destroy()).ignore();
            return;
          }
          final data = StringBuffer();
          sub = _idle(res, 'events')
              .cast<List<int>>()
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .listen(
                (line) {
                  if (line.isEmpty) {
                    if (data.isEmpty) return;
                    final text = data.toString();
                    data.clear();
                    try {
                      out.add(HubEvent.fromJson(jsonDecode(text)));
                    } on FormatException {
                      // unrecognised event: skipped
                    }
                  } else if (line.startsWith('data:')) {
                    if (data.isNotEmpty) data.write('\n');
                    data.write(line.substring(5).trimLeft());
                  }
                  // "id:", "event:" and the ": keep-alive" comments are not
                  // needed: the seq is in the JSON
                },
                onError: (Object e) {
                  if (!out.isClosed) out.addError(e is IOException ? HubUnreachable(e) : e);
                },
                onDone: () => out.close(),
                cancelOnError: true,
              );
        } on Object catch (e) {
          if (!out.isClosed) {
            out.addError(e);
            await out.close();
          }
        }
      },
      // cancellation does not wait for the connection: an await here would
      // hang until the hub's next event
      onCancel: () {
        sub?.cancel().ignore();
      },
    );
    return out.stream;
  }

  /// Callbacks waiting on each abort future, behind a single listener per
  /// future. A future's listener cannot be removed, and the cancel token's
  /// future does not complete during a normal push: one `then` per blob kept
  /// every request, and through the progress callback every blob body, alive
  /// until the push ended (about 1 GB of memory per GB pushed).
  static final _abortWaiters = Expando<Set<void Function(Object)>>();

  /// How many transfers still wait on [abort]: for tests only.
  static int debugAbortWaiters(Future<Object> abort) => _abortWaiters[abort]?.length ?? 0;

  /// Calls [onAbort] if [abort] completes before the returned function is
  /// called; after that call nothing of [onAbort] stays referenced.
  static void Function() _onAbort(Future<Object>? abort, void Function(Object) onAbort) {
    if (abort == null) return () {};
    var waiters = _abortWaiters[abort];
    if (waiters == null) {
      final w = waiters = _abortWaiters[abort] = <void Function(Object)>{};
      unawaited(
        abort.then((reason) {
          for (final f in List.of(w)) {
            f(reason);
          }
          w.clear();
        }),
      );
    }
    waiters.add(onAbort);
    return () => waiters!.remove(onAbort);
  }

  // --- blob -------------------------------------------------------------------

  /// Uploads the blob [hash]: [size] bytes of [data], already compressed
  /// with [encoding] if given (the hub verifies the decompressed content).
  /// [onProgress] receives the bytes sent.
  Future<void> uploadBlob(
    String pushId,
    String hash,
    int size,
    Stream<List<int>> data, {
    void Function(int sent)? onProgress,
    Future<Object>? abort,
    BlobCoding? encoding,
  }) async {
    final req = await _open('PUT', _u('pushes/${_seg(pushId)}/blobs/$hash'));
    req.headers
      ..contentType = ContentType.binary
      ..contentLength = size;
    if (encoding != null) req.headers.set(HttpHeaders.contentEncodingHeader, encoding.header);
    final watch = _Watchdog(idleTimeout, () => req.abort(TransferStalled('upload $hash')));
    Object? aborted;
    final detach = _onAbort(abort, (reason) {
      aborted = reason;
      req.abort(reason);
    });
    try {
      await req.addStream(
        data.map((b) {
          watch.kick();
          onProgress?.call(b.length);
          return b;
        }),
      );
      final res = await _close(req);
      watch.kick();
      await _drainOrThrow(res);
    } on TransferStalled {
      rethrow;
    } on ApiError {
      rethrow;
    } on IOException catch (e) {
      if (aborted != null) throw aborted!;
      throw watch.fired ? TransferStalled('upload $hash') : HubUnreachable(e);
    } finally {
      watch.stop();
      detach();
    }
  }

  /// Downloads a blob (or a range with [offset]) into [sink]. Returns the
  /// bytes received, decompressed. [onProgress] receives the bytes as they
  /// come.
  ///
  /// With [size], the blob's size from the manifest, the hub may send it
  /// as zstd (hubs from 0.1.8 send a stored zstd blob as it is): it is
  /// decoded here, and [onProgress] gets the difference once decoded, so
  /// its total is still the blob's size. gzip is decoded by [HttpClient].
  Future<int> downloadBlob(
    String hash,
    void Function(Uint8List chunk) sink, {
    void Function(int received)? onProgress,
    int offset = 0,
    int? size,
  }) async {
    final req = await _open('GET', _u('blobs/$hash'));
    if (offset > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
    if (offset == 0 && size != null) {
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'zstd, gzip');
    }
    final watch = _Watchdog(idleTimeout, () => req.abort(TransferStalled('download $hash')));
    var got = 0;
    try {
      final res = await _close(req);
      watch.kick();
      if (res.statusCode != 200 && res.statusCode != 206) await _drainOrThrow(res);
      watch.stop();
      final zstd =
          res.headers.value(HttpHeaders.contentEncodingHeader)?.trim().toLowerCase() ==
          BlobCoding.zstd.header;
      if (zstd) {
        if (size == null) throw HubUnreachable('blob $hash: zstd body not asked for');
        final buf = BytesBuilder(copy: false);
        await for (final b in _idle(res, 'download $hash')) {
          buf.add(b);
          // a frame is at most a few bytes longer than its content
          if (buf.length > size + 1024) {
            throw HubUnreachable('blob $hash: compressed body larger than the blob');
          }
          onProgress?.call(b.length);
        }
        final wire = buf.length;
        final Uint8List raw;
        try {
          raw = await zstdDecodeAsync(buf.takeBytes(), size);
        } on FormatException catch (e) {
          throw HubUnreachable('blob $hash: $e');
        }
        sink(raw);
        onProgress?.call(raw.length - wire);
        return raw.length;
      }
      await for (final b in _idle(res, 'download $hash')) {
        final u = b is Uint8List ? b : Uint8List.fromList(b);
        sink(u);
        got += u.length;
        onProgress?.call(u.length);
      }
      return got;
    } on ApiError {
      rethrow;
    } on TransferStalled {
      rethrow;
    } on IOException catch (e) {
      throw watch.fired ? TransferStalled('download $hash') : HubUnreachable(e);
    } finally {
      watch.stop();
    }
  }

  // --- internals --------------------------------------------------------------

  static final _rnd = Random.secure();
  static String _newRequestId() =>
      List.generate(4, (_) => _rnd.nextInt(256).toRadixString(16).padLeft(2, '0')).join();

  Future<HttpClientRequest> _open(String method, Uri uri) async {
    try {
      final req = await _http.openUrl(method, uri);
      req.headers
        ..set(csrfHeader, '1')
        // chosen here: it is known even if the response never arrives
        ..set(requestIdHeader, _newRequestId())
        ..set(HttpHeaders.userAgentHeader, userAgent);
      return req;
    } on IOException catch (e) {
      throw HubUnreachable(e);
    }
  }

  Future<HttpClientResponse> _close(HttpClientRequest req) async {
    try {
      return await req.close();
    } on IOException catch (e) {
      throw HubUnreachable(e);
    }
  }

  Future<Object?> _json(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool gzipBody = false,
  }) async {
    final req = await _open(method, _u(path, query));
    final watch = _Watchdog(idleTimeout, () => req.abort(TransferStalled('$method $path')));
    try {
      if (body != null) {
        var bytes = utf8.encode(jsonEncode(body));
        req.headers.contentType = ContentType.json;
        if (gzipBody) {
          bytes = Uint8List.fromList(gzip.encode(bytes));
          req.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
        }
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      final res = await _close(req);
      watch.kick();
      watch.stop();
      final raw = BytesBuilder(copy: false);
      await for (final b in _idle(res, '$method $path')) {
        raw.add(b);
      }
      final text = utf8.decode(raw.takeBytes(), allowMalformed: true);
      final Object? decoded;
      try {
        decoded = text.isEmpty ? null : jsonDecode(text);
      } on FormatException {
        if (res.statusCode >= 400) {
          throw ApiError(ErrorCode.internal, 'HTTP ${res.statusCode}', status: res.statusCode);
        }
        rethrow;
      }
      if (res.statusCode >= 400) throw ApiError.fromJson(decoded, status: res.statusCode);
      return decoded;
    } on IOException catch (e) {
      throw watch.fired ? TransferStalled('$method $path') : HubUnreachable(e);
    } finally {
      watch.stop();
    }
  }

  Future<void> _drainOrThrow(HttpClientResponse res) async {
    final raw = BytesBuilder(copy: false);
    await for (final b in res) {
      raw.add(b);
    }
    if (res.statusCode < 400) return;
    Object? j;
    try {
      j = jsonDecode(utf8.decode(raw.takeBytes(), allowMalformed: true));
    } on FormatException {
      j = null;
    }
    throw ApiError.fromJson(j, status: res.statusCode);
  }

  /// The response stream with the watchdog: if more than [idleTimeout] passes
  /// between two pieces the subscription is cancelled (and the connection
  /// closes).
  Stream<List<int>> _idle(Stream<List<int>> s, String what) => s.timeout(
    idleTimeout,
    onTimeout: (sink) {
      sink
        ..addError(TransferStalled(what))
        ..close();
    },
  );

  static String _seg(String s) => Uri.encodeComponent(s);
}

/// Timer that fires if nobody "kicks" it for [timeout].
final class _Watchdog {
  _Watchdog(this.timeout, this.onFire) {
    kick();
  }

  final Duration timeout;
  final void Function() onFire;
  Timer? _t;
  bool fired = false;

  void kick() {
    _t?.cancel();
    _t = Timer(timeout, () {
      fired = true;
      onFire();
    });
  }

  void stop() => _t?.cancel();
}

/// A page of `GET /events`: [events] in the order of the request (oldest
/// first with `after`, most recent first with `before`), [last] = last seq
/// of the hub, [oldest] = the oldest still on disk, [more] = there are
/// more beyond this page.
final class EventPage {
  const EventPage({required this.events, this.last, this.oldest, this.more = false});

  factory EventPage.fromJson(Object? j) {
    if (j is! Map<String, Object?>) throw const FormatException('events: expected an object');
    final list = j['events'];
    if (list is! List<Object?>) throw const FormatException('events: expected a list');
    return EventPage(
      events: [for (final e in list) HubEvent.fromJson(e)],
      last: j['last'] as int?,
      oldest: j['oldest'] as int?,
      more: j['more'] == true,
    );
  }

  final List<HubEvent> events;
  final int? last;
  final int? oldest;
  final bool more;
}
