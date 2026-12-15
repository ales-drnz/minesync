// Only for tests (of this package and of its users): it is not exported by
// package:ms_core/ms_core.dart.
// In-memory fake hub for the engine tests: same v1 API, same essential
// rules (lock, compare-and-swap, deletion guard, idempotent commit) and
// injectable faults. The real hub has its own tests in apps/hub.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:ms_protocol/ms_protocol.dart';

import '../src/compress.dart';

final class _Space {
  _Space(this.id, this.name);
  final String id;
  final String name;
  final gens = <Generation>[];
  String? lockToken;
  String? lockOwner;
  DateTime lockBeat = DateTime.now();

  /// Effective settings returned by GET /spaces/{id} (null = the hub does
  /// not send them).
  SpaceSettings? settings;
}

final class _Push {
  _Push(this.space, this.begin, this.owner);
  final _Space space;
  final PushBegin begin;
  final String owner;
  GenerationSummary? committed;

  /// Size of blob [h] in the pushed manifest.
  int sizeOf(String h) {
    for (final e in begin.manifest.files.values) {
      for (final c in e.chunks ?? [Chunk(e.h, e.size)]) {
        if (c.h == h) return c.size;
      }
    }
    throw const ApiError(ErrorCode.badRequest, 'not in push');
  }
}

/// Binary body for a response of [FakeHub.stubs].
final class FakeBytes {
  FakeBytes(this.bytes, {ContentType? contentType, this.declaredLength, this.chunked = false})
    : contentType = contentType ?? ContentType.binary;

  final List<int> bytes;
  final ContentType contentType;

  /// Content-Length declared if different from the real length (truncated
  /// response).
  final int? declaredLength;

  /// Without Content-Length.
  final bool chunked;
}

final class FakeHub {
  FakeHub._(this._server);

  static Future<FakeHub> start() async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final hub = FakeHub._(s);
    s.listen(hub._handle);
    return hub;
  }

  final HttpServer _server;
  Uri get uri => Uri.parse('http://127.0.0.1:${_server.port}/');

  final blobs = <String, Uint8List>{};
  final _spaces = <String, _Space>{};
  final _pushes = <String, _Push>{};
  var _seq = 0;

  /// Identity of the caller (the real hub derives it from the network).
  String member = 'alice';
  bool admin = false;
  Duration lockTtl = const Duration(seconds: 90);
  int heartbeatMs = 20000;

  // --- injectable faults ---
  /// The next commit succeeds but the response is lost.
  bool dropNextCommitResponse = false;

  /// Commits whose response is lost (beyond the client's retries: the
  /// connection closes at every request, even on replays).
  int dropCommitResponses = 0;

  /// Blob uploads that arrived gzip-compressed.
  int gzipPuts = 0;

  /// Blob uploads that arrived zstd-compressed.
  int zstdPuts = 0;

  /// Upload encodings announced at push begin: a hub before 0.1.8 does not
  /// announce any (null), and clients fall back to gzip.
  List<String>? encodings = const ['zstd', 'gzip'];

  /// Blob downloads served zstd-compressed (the client asked for it).
  int zstdGets = 0;

  /// Whether downloads are served as zstd when the client accepts it, as
  /// hubs from 0.1.8 do for blobs stored compressed.
  bool serveZstd = true;

  /// Blobs served corrupted.
  final corrupt = <String>{};

  /// Blobs whose download stops halfway without closing.
  final stall = <String>{};

  /// Hub "switched off": every connection closes without a response.
  bool down = false;

  /// Commits fail with disk_full (an error that is not retried).
  bool failCommits = false;

  /// Counters for the assertions.
  final calls = <String, int>{};
  final putCounts = <String, int>{};
  final missingHeader = <String>[];

  /// Force-closes the server. A request still being read or answered (a
  /// heartbeat in flight) then fails inside the handler: that is the close,
  /// not a test failure.
  Future<void> close() {
    _closed = true;
    return _server.close(force: true);
  }

  bool _closed = false;

  // --- convenience API to set up scenarios ---

  String createSpace(String name) {
    final id = name.toLowerCase();
    _spaces[id] = _Space(id, name);
    return id;
  }

  Generation? head(String id) => _spaces[id]!.gens.lastOrNull;

  /// Who holds the lock of [id] (null if free).
  String? lockOwnerOf(String id) => _spaces[id]!.lockToken == null ? null : _spaces[id]!.lockOwner;

  /// Effective settings of the space (sessions, history, protections), as the
  /// real hub computes them; they also apply to the fake's deletion
  /// guard.
  void setSettings(String id, SpaceSettings? s) => _spaces[id]!.settings = s;

  /// Writes a generation directly (as if someone else had uploaded it).
  Generation commitDirect(String id, Map<String, List<int>> files, {String author = 'bob'}) {
    final s = _spaces[id]!;
    final entries = <String, FileEntry>{};
    for (final f in files.entries) {
      final h = crypto.sha256.convert(f.value).toString();
      blobs[h] = Uint8List.fromList(f.value);
      entries[f.key] = FileEntry(size: f.value.length, h: h);
    }
    return _addGen(s, Manifest(entries), author, '', GenerationKind.push);
  }

  /// Replaces the content of the last generation keeping the number (hub
  /// restored from a backup).
  void rewriteHead(String id, Map<String, List<int>> files) {
    final s = _spaces[id]!;
    final old = s.gens.removeLast();
    final g = commitDirect(id, files);
    s.gens.removeLast();
    s.gens.add(
      Generation(
        GenerationSummary(
          n: old.n,
          parent: old.summary.parent,
          digest: g.digest,
          authorId: 'bob',
          author: 'bob',
          message: '',
          ts: 0,
          kind: GenerationKind.push,
          stats: g.summary.stats,
        ),
        g.manifest,
      ),
    );
  }

  /// Takes the lock like another member.
  void stealLock(String id, String who) {
    final s = _spaces[id]!;
    s.lockToken = 'stolen-$who';
    s.lockOwner = who;
    s.lockBeat = DateTime.now();
  }

  Generation _addGen(_Space s, Manifest m, String author, String msg, GenerationKind kind) {
    final prev = s.gens.lastOrNull?.manifest ?? Manifest.empty;
    final d = ManifestDiff(prev, m);
    final g = Generation(
      GenerationSummary(
        n: s.gens.length + 1,
        parent: s.gens.length,
        digest: m.digest(),
        authorId: author,
        author: author,
        message: msg,
        ts: DateTime.now().millisecondsSinceEpoch,
        kind: kind,
        stats: GenerationStats(
          files: m.length,
          size: m.totalSize,
          added: d.added.length,
          changed: d.changed.length,
          removed: d.removed.length,
        ),
      ),
      m,
    );
    s.gens.add(g);
    return g;
  }

  bool _lockLive(_Space s) =>
      s.lockToken != null && DateTime.now().difference(s.lockBeat) < lockTtl;

  // --- HTTP ---

  Future<void> _handle(HttpRequest req) async {
    try {
      await _serve(req);
    } on Object {
      if (!_closed) rethrow;
    }
  }

  Future<void> _serve(HttpRequest req) async {
    if (down) {
      (await req.response.detachSocket(writeHeaders: false)).destroy();
      return;
    }
    final res = req.response;
    final segs = req.uri.pathSegments.skip(2).toList(); // after api/v1
    final key =
        '${req.method} ${segs.isEmpty ? '' : segs.first}${segs.length > 2 ? '/${segs[2]}' : ''}';
    calls[key] = (calls[key] ?? 0) + 1;
    if (req.headers.value(csrfHeader) != '1') missingHeader.add(key);
    try {
      final out = await _route(req, segs);
      if (out == _streamed) return;
      res.statusCode = 200;
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode(out));
    } on ApiError catch (e) {
      res.statusCode = e.code.status;
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode(e.toJson()));
    }
    await res.close();
  }

  static const _streamed = Object();

  Future<Object?> _body(HttpRequest req) async {
    var bytes = await req.fold<List<int>>([], (a, b) => a..addAll(b));
    if (req.headers.value(HttpHeaders.contentEncodingHeader) == 'gzip') {
      bytes = gzip.decode(bytes);
    }
    return bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes));
  }

  final _gone = <String>{};

  /// Deletes the space (like an admin from the hub).
  void deleteSpace(String id) {
    _spaces.remove(id);
    _gone.add(id);
  }

  /// Last LockInfo received for the space (acquisition or heartbeat).
  final lockInfos = <String, Map<String, Object?>>{};

  _Space _space(String id) =>
      _spaces[id] ??
      (throw _gone.contains(id)
          ? const ApiError(ErrorCode.spaceGone, 'space deleted')
          : const ApiError(ErrorCode.notFound, 'no such space'));

  /// Responses prepared by tests for the routes the fake does not implement
  /// (or to replace one): key `METHOD path` after `api/v1/`, e.g.
  /// `POST spaces/survival/lock/port-check`. The function receives the query
  /// and the JSON body and returns the response body, or [FakeBytes]; it may
  /// throw an [ApiError].
  final stubs = <String, Object? Function(Map<String, String> query, Object? body)>{};

  /// Requests that reached the routes of [stubs], in order.
  final stubbed = <({String key, Map<String, String> query, Object? body})>[];

  Future<Object?> _route(HttpRequest req, List<String> s) async {
    final m = req.method;
    final stubKey = '$m ${s.join('/')}';
    final stub = stubs[stubKey];
    if (stub != null) {
      final body = await _body(req);
      stubbed.add((key: stubKey, query: req.uri.queryParameters, body: body));
      final out = stub(req.uri.queryParameters, body);
      if (out is FakeBytes) {
        final res = req.response
          ..statusCode = 200
          ..headers.contentType = out.contentType;
        if (!out.chunked) res.contentLength = out.declaredLength ?? out.bytes.length;
        res.add(out.bytes);
        try {
          await res.close();
        } on Object {
          // body shorter than declared: the connection closes
        }
        return _streamed;
      }
      return out;
    }
    if (s.length == 1 && s[0] == 'hub') {
      return {'name': 'test', 'version': '0.1.0', 'api': 1, 'time': 0};
    }
    if (s.length == 2 && s[0] == 'spaces' && m == 'GET') {
      final sp = _space(s[1]);
      return _details(sp);
    }
    if (s.length == 4 && s[0] == 'spaces' && s[2] == 'generations' && m == 'GET') {
      final sp = _space(s[1]);
      final g = s[3] == 'head'
          ? sp.gens.lastOrNull
          : sp.gens.where((g) => g.n == int.parse(s[3])).firstOrNull;
      if (g == null) throw const ApiError(ErrorCode.notFound, 'no such generation');
      return g.toJson();
    }
    if (s.length >= 3 && s[0] == 'spaces' && s[2] == 'lock') {
      final sp = _space(s[1]);
      final body = await _body(req) as Map<String, Object?>?;
      final info = body?['info'];
      if (info is Map<String, Object?>) lockInfos[sp.id] = info;
      if (s.length == 4 && s[3] == 'heartbeat') {
        if (body!['token'] != sp.lockToken) throw const ApiError(ErrorCode.lockLost, 'lock lost');
        sp.lockBeat = DateTime.now();
        return {'ok': true};
      }
      if (m == 'POST') {
        if (_lockLive(sp) && sp.lockOwner != member && body?['force'] != true) {
          throw ApiError(ErrorCode.locked, 'locked', details: {'owner': sp.lockOwner});
        }
        sp.lockToken = 'tok-${++_seq}';
        sp.lockOwner = member;
        sp.lockBeat = DateTime.now();
        return LockGrant(
          token: sp.lockToken!,
          ttlMs: lockTtl.inMilliseconds,
          heartbeatMs: heartbeatMs,
        ).toJson();
      }
      if (m == 'DELETE') {
        if (body?['token'] == sp.lockToken) sp.lockToken = null;
        return {'ok': true};
      }
    }
    if (s.length == 3 && s[0] == 'spaces' && s[2] == 'pushes' && m == 'POST') {
      final sp = _space(s[1]);
      final p = PushBegin.fromJson(await _body(req));
      if (!_lockLive(sp) || p.lockToken != sp.lockToken) {
        throw const ApiError(ErrorCode.locked, 'no lock');
      }
      final head = sp.gens.lastOrNull;
      if (p.parent != (head?.n ?? 0) || p.parentDigest != (head?.digest ?? emptyDigest)) {
        throw const ApiError(ErrorCode.staleBase, 'stale base');
      }
      final before = head?.manifest.length ?? 0;
      final removed = head == null ? 0 : ManifestDiff(head.manifest, p.manifest).removed.length;
      final guard = sp.settings?.protection ?? const ProtectionSettings();
      if (before >= guard.massDeleteMinFiles &&
          removed > before * guard.massDeleteRatio &&
          !(p.confirmMassDelete && admin)) {
        throw const ApiError(ErrorCode.massDelete, 'mass delete');
      }
      final id = 'push-${++_seq}';
      _pushes[id] = _Push(sp, p, member);
      final started = PushStarted(
        pushId: id,
        missing: [
          for (final b in p.manifest.blobs)
            if (!blobs.containsKey(b)) b,
        ],
      ).toJson();
      final enc = encodings;
      return enc == null ? (started..remove('encodings')) : {...started, 'encodings': enc};
    }
    if (s.length == 4 && s[0] == 'pushes' && s[2] == 'blobs' && m == 'PUT') {
      final p = _pushes[s[1]] ?? (throw const ApiError(ErrorCode.notFound, 'no push'));
      final h = s[3];
      putCounts[h] = (putCounts[h] ?? 0) + 1;
      if (!p.begin.manifest.blobs.contains(h)) {
        throw const ApiError(ErrorCode.badRequest, 'not in push');
      }
      var bytes = await req
          .fold<BytesBuilder>(BytesBuilder(), (a, b) => a..add(b))
          .then((b) => b.takeBytes());
      final enc = req.headers.value(HttpHeaders.contentEncodingHeader);
      if (enc == 'gzip') {
        gzipPuts++;
        bytes = Uint8List.fromList(gzip.decode(bytes));
      } else if (enc == 'zstd' && (encodings ?? const []).contains('zstd')) {
        zstdPuts++;
        try {
          bytes = zstdDecode(bytes, p.sizeOf(h));
        } on FormatException {
          throw const ApiError(ErrorCode.badHash, 'bad zstd');
        }
      }
      if (crypto.sha256.convert(bytes).toString() != h) {
        throw const ApiError(ErrorCode.badHash, 'bad hash');
      }
      blobs[h] = bytes;
      return {'ok': true};
    }
    if (s.length == 3 && s[0] == 'pushes' && s[2] == 'commit' && m == 'POST') {
      final p = _pushes[s[1]] ?? (throw const ApiError(ErrorCode.notFound, 'no push'));
      if (failCommits) throw const ApiError(ErrorCode.diskFull, 'disk full');
      if (p.committed != null) {
        if (dropCommitResponses > 0) {
          dropCommitResponses--;
          await req.response.detachSocket().then((sock) => sock.destroy());
          return _streamed;
        }
        return p.committed!.toJson();
      }
      final sp = p.space;
      if (!_lockLive(sp) || p.begin.lockToken != sp.lockToken) {
        throw const ApiError(ErrorCode.lockLost, 'lock lost');
      }
      final missing = [
        for (final b in p.begin.manifest.blobs)
          if (!blobs.containsKey(b)) b,
      ];
      if (missing.isNotEmpty) {
        throw ApiError(ErrorCode.pushIncomplete, 'missing', details: {'missing': missing});
      }
      final head = sp.gens.lastOrNull;
      if (p.begin.parent != (head?.n ?? 0)) throw const ApiError(ErrorCode.staleBase, 'stale');
      final g = _addGen(sp, p.begin.manifest, p.owner, p.begin.message, p.begin.kind);
      p.committed = g.summary;
      if (dropNextCommitResponse || dropCommitResponses > 0) {
        dropNextCommitResponse = false;
        if (dropCommitResponses > 0) dropCommitResponses--;
        await req.response.detachSocket().then((sock) => sock.destroy());
        return _streamed;
      }
      return g.summary.toJson();
    }
    if (s.length == 2 && s[0] == 'blobs' && m == 'GET') {
      final b = blobs[s[1]] ?? (throw const ApiError(ErrorCode.notFound, 'no blob'));
      final res = req.response..headers.contentType = ContentType.binary;
      if (stall.contains(s[1])) {
        res.contentLength = b.length;
        res.add(b.sublist(0, b.length ~/ 2));
        await res.flush();
        await Future<void>.delayed(const Duration(hours: 1));
        return _streamed;
      }
      final out = Uint8List.fromList(b);
      if (corrupt.contains(s[1]) && out.isNotEmpty) out[0] ^= 0xff;
      final acceptsZstd = (req.headers.value(HttpHeaders.acceptEncodingHeader) ?? '')
          .split(',')
          .any((e) => e.trim() == 'zstd');
      if (serveZstd && acceptsZstd && req.headers.value(HttpHeaders.rangeHeader) == null) {
        zstdGets++;
        res.headers.set(HttpHeaders.contentEncodingHeader, 'zstd');
        res.add(zstdEncode(out));
        await res.close();
        return _streamed;
      }
      res.add(out);
      await res.close();
      return _streamed;
    }
    throw ApiError(ErrorCode.notFound, 'no route ${req.method} ${req.uri.path}');
  }

  Map<String, Object?> _details(_Space sp) => SpaceDetails(
    SpaceSummary(
      id: sp.id,
      name: sp.name,
      profile: Profile.minecraft,
      createdAt: 0,
      head: sp.gens.lastOrNull?.summary,
      lock: null,
    ),
    exclusions: minecraftExclusions,
    ownExclusions: const [],
    settings: sp.settings,
  ).toJson();
}
