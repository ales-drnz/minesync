part of '../server.dart';

/// From the raw request to its route: guards, identity, bodies, errors.
extension HubRequests on Hub {
  /// Allowed Host: a literal IP, localhost, a name in the hub's DNS zone or
  /// in MINESYNC_HOSTS (port ignored, case-insensitive).
  bool hostAllowed(String? raw) {
    if (raw == null) return false;
    var h = raw.trim().toLowerCase();
    if (h.isEmpty) return false;
    if (h.startsWith('[')) {
      final e = h.indexOf(']');
      if (e < 0) return false;
      return InternetAddress.tryParse(h.substring(1, e))?.type == InternetAddressType.IPv6;
    }
    final colon = h.indexOf(':');
    if (colon >= 0) {
      if (h.lastIndexOf(':') != colon) return InternetAddress.tryParse(h) != null;
      h = h.substring(0, colon);
    }
    if (h.endsWith('.')) h = h.substring(0, h.length - 1);
    if (h.isEmpty) return false;
    if (InternetAddress.tryParse(h) != null) return true;
    if (h == 'localhost' || h.endsWith('.localhost')) return true;
    final zone = config.dnsZone;
    if (zone != null && zone.isNotEmpty && (h == zone || h.endsWith('.$zone'))) return true;
    return config.allowedHosts.any((a) => a.toLowerCase() == h);
  }

  // ---------------------------------------------------------------- request

  String _rid(HttpRequest req) => _ridOf[req] ??= () {
    final h = req.headers.value(requestIdHeader);
    if (validRequestId(h)) return h!;
    return List.generate(
      4,
      (_) => _ridRandom.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }();

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    final rid = _rid(req);
    res.headers
      ..set(requestIdHeader, rid)
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('X-Frame-Options', 'DENY')
      ..set('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'")
      ..set(HttpHeaders.cacheControlHeader, 'no-store');
    try {
      if (!hostAllowed(req.headers.value(HttpHeaders.hostHeader))) {
        throw const ApiError(ErrorCode.forbidden, 'host not allowed');
      }
      if (_changesState(req.method)) {
        if (req.headers.value(csrfHeader) != '1') {
          throw const ApiError(ErrorCode.forbidden, 'missing X-MineSync header');
        }
        if (req.headers.value('Sec-Fetch-Site')?.toLowerCase() == 'cross-site') {
          throw const ApiError(ErrorCode.forbidden, 'cross-site request refused');
        }
      }
      final segs = req.uri.pathSegments;
      // /dl/<file> and web UI: outside /api/v1, before the added routes
      if (segs.isEmpty || segs[0] != _apiBase[0]) {
        if (await downloads.handle(req, () => _identify(req))) return;
        if (await web?.handle(req) ?? false) return;
      }
      if (segs.length < 2 || segs[0] != _apiBase[0] || segs[1] != _apiBase[1]) {
        for (final r in rawRoutes.toList()) {
          if (await r(req)) return;
        }
        throw const ApiError(ErrorCode.notFound, 'no such endpoint');
      }
      final who = await identify(req);
      if (who == null) {
        throw const ApiError(
          ErrorCode.unauthenticated,
          'this device is not a member of the private network: join the network to use the hub',
        );
      }
      await _route(req, who, members.isAdmin(who), segs.sublist(2));
    } on ApiError catch (e) {
      await _error(req, e);
    } on ManifestError catch (e) {
      await _error(
        req,
        ApiError(
          ErrorCode.badPath,
          'invalid path "${e.path}" (${e.reason})',
          details: {'path': e.path, 'reason': e.reason},
        ),
      );
    } on FormatException catch (e) {
      await _error(req, ApiError(ErrorCode.badRequest, 'bad request: ${e.message}'));
    } on HttpException catch (e) {
      // client dropped mid-request
      _log('hub: [$rid] ${req.method} ${req.uri.path}: connection interrupted ($e)');
      try {
        await res.close();
      } catch (_) {
        // already closed
      }
    } catch (e, st) {
      if (isNoSpace(e)) {
        // The volume filled up halfway through a write (an upload, a
        // generation): the threshold of checkDisk was not enough. Clients
        // know disk_full and do not retry it, unlike a 500 internal.
        _log('hub: [$rid] ${req.method} ${req.uri.path}: disk full ($e)');
        await _error(
          req,
          const ApiError(ErrorCode.diskFull, 'hub storage is full: no space left on the device'),
        );
        return;
      }
      _log('hub: [$rid] ${req.method} ${req.uri.path}: $e\n$st');
      await _error(req, const ApiError(ErrorCode.internal, 'internal error'));
    }
  }

  /// The calling member, only from the socket address (X-Forwarded-For and
  /// the like never count); null if unknown. Records it as seen.
  Future<Identity?> identify(HttpRequest req) async {
    final remote = req.connectionInfo?.remoteAddress;
    final who = remote == null ? null : await _resolver.resolve(remote, local: _localOf[req]);
    if (who != null) members.seen(who);
    return who;
  }

  /// JSON response (for [apiRoutes]).
  Future<void> sendJson(HttpRequest req, Object? body, {int status = 200}) =>
      _json(req, body, status: status);

  Future<void> _error(HttpRequest req, ApiError e) async {
    final res = req.response;
    try {
      res
        ..statusCode = e.httpStatus
        ..headers.contentType = ContentType.json
        // the request body may not have been fully read
        ..persistentConnection = false
        ..write(jsonEncode(e.withRequestId(_ridOf[req]).toJson()));
      await res.close();
    } on StateError {
      // headers already sent (stream): just close
      await res.close();
    } on HttpException {
      // client already gone
    }
  }

  Future<void> _json(HttpRequest req, Object? body, {int status = 200}) async {
    final res = req.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await res.close();
  }

  bool _gzip(HttpRequest req) =>
      req.headers.value(HttpHeaders.contentEncodingHeader)?.toLowerCase().trim() == 'gzip';

  bool _zstd(HttpRequest req) =>
      req.headers.value(HttpHeaders.contentEncodingHeader)?.toLowerCase().trim() ==
      BlobCoding.zstd.header;

  Stream<List<int>> _body(HttpRequest req) {
    return _gzip(req) ? gzip.decoder.bind(req) : req;
  }

  /// JSON body within [limit] bytes (after gzip decompression). With
  /// [idle], a body that sends nothing for that long fails with 400.
  Future<Object?> _readJson(HttpRequest req, {int limit = _smallJson, Duration? idle}) async {
    if (!_gzip(req) && req.contentLength > limit) {
      throw ApiError(
        ErrorCode.tooLarge,
        'body larger than $limit bytes',
        details: {'limit': limit},
      );
    }
    final b = BytesBuilder(copy: false);
    var n = 0;
    try {
      var body = _body(req);
      if (idle != null) {
        body = body.timeout(
          idle,
          onTimeout: (sink) => sink
            ..addError(ApiError(ErrorCode.badRequest, 'body stalled for ${idle.inSeconds} s'))
            ..close(),
        );
      }
      await for (final c in body) {
        n += c.length;
        if (n > limit) {
          throw ApiError(
            ErrorCode.tooLarge,
            'body larger than $limit bytes',
            details: {'limit': limit},
          );
        }
        b.add(c);
      }
    } on FormatException {
      throw const ApiError(ErrorCode.badRequest, 'invalid gzip body');
    }
    if (b.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(b.takeBytes()));
    } on FormatException {
      throw const ApiError(ErrorCode.badRequest, 'invalid JSON body');
    }
  }

  Future<Map<String, Object?>> _readObject(
    HttpRequest req, {
    int limit = _smallJson,
    bool optional = false,
  }) async {
    final j = await _readJson(req, limit: limit);
    if (j == null && optional) return const {};
    if (j is! Map<String, Object?>) {
      throw const ApiError(ErrorCode.badRequest, 'expected a JSON object');
    }
    return j;
  }
}

bool _changesState(String m) => m == 'POST' || m == 'PUT' || m == 'PATCH' || m == 'DELETE';

bool _accepts(HttpRequest req, String coding) =>
    (req.headers[HttpHeaders.acceptEncodingHeader] ?? const [])
        .expand((v) => v.split(','))
        .map((v) => v.split(';').first.trim().toLowerCase())
        .contains(coding);

/// `info` of a lock request. The port is checked here and not in
/// LockInfo.fromJson, which also reads lock.json files and hub responses
/// written before the check existed.
LockInfo _lockInfo(Object? j) {
  final info = LockInfo.fromJson(j);
  final port = info.port;
  if (port != null && (port < 1 || port > 65535)) {
    throw ApiError(
      ErrorCode.badRequest,
      'info.port: expected 1-65535, got $port',
      details: const {'field': 'info.port'},
    );
  }
  return info;
}

int? _intParam(HttpRequest req, String k, {int min = 0}) {
  final v = req.uri.queryParameters[k];
  if (v == null) return null;
  final n = int.tryParse(v);
  if (n == null || n < min) throw ApiError(ErrorCode.badRequest, 'parameter $k: invalid value');
  return n;
}

String _hash(String h) =>
    isHash(h) ? h : throw const ApiError(ErrorCode.badRequest, 'invalid blob hash');

/// Address of the caller's socket, in canonical form.
String? _remoteIp(HttpRequest req) {
  final a = req.connectionInfo?.remoteAddress;
  return a == null ? null : canonicalIp(a);
}

void _admin(bool admin) {
  if (!admin) throw const ApiError(ErrorCode.forbidden, 'admin only');
}
