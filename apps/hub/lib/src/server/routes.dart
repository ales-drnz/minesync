part of '../server.dart';

/// The endpoints under /api/v1.
extension HubRoutes on Hub {
  ZtnetStatus ztnetStatus() {
    final z = ztnet;
    if (z == null) return const ZtnetStatus(state: ZtnetState.off);
    return ZtnetStatus(
      state: z.down ? ZtnetState.error : ZtnetState.ok,
      members: z.authorizedCount,
      lastRefresh: z.lastRefresh,
      lastError: z.lastError,
      lastErrorAt: z.lastErrorAt,
      url: config.ztnetUrl,
      tokenHint: _hint(config.ztnetToken),
      networkHint: _hint(config.ztnetNetwork),
    );
  }

  MemberList memberList() => MemberList(members: members.list(ztnet?.roster), ztnet: ztnetStatus());

  Future<MemberInfo> _setRole(Identity who, String id, Object? body) async {
    final b = body is Map<String, Object?> ? body : const <String, Object?>{};
    final MemberRole role;
    try {
      role = MemberRole.parse(b['role']);
    } on FormatException {
      throw const ApiError(
        ErrorCode.badRequest,
        'role: expected admin or member',
        details: {'field': 'role'},
      );
    }
    final all = members.list(ztnet?.roster);
    final m = all.where((m) => m.id == id).firstOrNull;
    if (m == null) throw ApiError(ErrorCode.notFound, 'member $id: not found');
    if (m.role == role) return m;
    if (role == MemberRole.member) {
      if (m.fromConfig) {
        throw ApiError(
          ErrorCode.fromConfig,
          'member ${m.name} is an admin from MINESYNC_ADMINS',
          details: {'memberId': id},
        );
      }
      if (!all.any((o) => o.id != id && o.role == MemberRole.admin && o.authorized)) {
        throw const ApiError(ErrorCode.lastAdmin, 'the hub would be left without an admin');
      }
    }
    await members.setRole(id, m.name, role == MemberRole.admin ? Role.admin : Role.member);
    events.publish(
      EventType.memberRole,
      actor: who.name,
      data: {'memberId': id, 'member': m.name, 'role': role.name},
    );
    return members.list(ztnet?.roster).firstWhere((x) => x.id == id);
  }

  Future<SystemInfo> systemInfo() async => SystemInfo(
    version: minesyncVersion,
    startedAt: startedAt,
    time: store.clock.wallMs(),
    disk: store.diskInfo(),
    http: config.http,
    dns: dns.toStatus(),
    dataDir: config.dataDir,
    allowedHosts: config.allowedHosts,
    admins: config.admins,
    minFreeEnv: config.minFree,
    dlDir: config.dlDir,
    updates: await extras.updates(),
    timeZone: config.timeZone,
    webDir: config.webDir,
    webBuild: extras.webBuild(),
  );

  /// `GET /spaces/{id}/generations/{n|head}`: ETag = number and digest (a
  /// generation never changes again), If-None-Match -> 304, gzip if the
  /// client accepts it. Only the head stays in memory.
  Future<void> _generation(HttpRequest req, String id, int? n) async {
    final g = await store.generation(id, n);
    final head = n == null || g.n == (await store.generation(id, null)).n;
    var e = _headBody[id];
    if (e == null || e.n != g.n || e.digest != g.digest) {
      e = _EncodedGen(g.n, g.digest, utf8.encode(jsonEncode(g.toJson())));
      if (head) {
        final live = {for (final s in store.listSpaces()) s.id};
        _headBody
          ..removeWhere((k, _) => !live.contains(k))
          ..[id] = e;
      }
    }
    final res = req.response
      ..statusCode = 200
      ..headers.contentType = ContentType.json
      ..headers.set(HttpHeaders.etagHeader, e.etag)
      ..headers.set(HttpHeaders.varyHeader, 'Accept-Encoding');
    final inm = req.headers.value(HttpHeaders.ifNoneMatchHeader);
    if (inm != null && inm.split(',').map((s) => s.trim()).contains(e.etag)) {
      res.statusCode = HttpStatus.notModified;
      return res.close();
    }
    final accepts = (req.headers.value(HttpHeaders.acceptEncodingHeader) ?? '')
        .toLowerCase()
        .contains('gzip');
    List<int> body = e.json;
    if (accepts && e.json.length >= _gzipFrom) {
      final json = e.json;
      final List<int> gz = e.gz ?? await Isolate.run(() => gzip.encode(json));
      e.gz = gz;
      body = gz;
      res.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
    }
    res
      ..contentLength = body.length
      ..add(body);
    await res.close();
  }

  Future<void> _zip(HttpRequest req, String id, int? n) async {
    final z = await store.exportZip(id, n);
    final res = req.response;
    Timer? watch;
    try {
      res
        ..statusCode = 200
        ..persistentConnection = false
        ..headers.contentType = ContentType('application', 'zip')
        ..headers.set('Content-Disposition', 'attachment; filename="${z.fileName}"')
        ..contentLength = z.plan.length;
      // the body goes straight onto the socket: if the client stops reading
      // for more than exportIdle the connection is closed and the blobs go
      // back to the GC (an ongoing HTTP response has no timeouts of its own)
      final socket = await res.detachSocket();
      var moved = true;
      watch = Timer.periodic(config.exportIdle, (_) {
        if (!moved) {
          _log('hub: ZIP export of $id stalled for ${config.exportIdle.inSeconds} s, closed');
          socket.destroy();
        }
        moved = false;
      });
      try {
        await z.plan.write(socket, store.blobs.openRaw, progress: () => moved = true);
        await socket.close();
      } catch (e) {
        // headers already sent: the response stays short and the connection
        // is closed (Content-Length tells the client it is incomplete)
        _log('hub: ZIP export of $id interrupted: $e');
      } finally {
        socket.destroy();
      }
    } finally {
      watch?.cancel();
      z.release();
    }
  }

  Future<void> _route(HttpRequest req, Identity who, bool admin, List<String> p) async {
    if (await _world.handle(req, who, admin, p)) return;
    switch ((req.method, p)) {
      case ('GET', ['hub']):
        final settings = store.settings;
        return _json(
          req,
          HubInfo(
            name: settings.hubName,
            version: minesyncVersion,
            api: apiVersion,
            time: store.clock.wallMs(),
            disk: store.diskInfo(),
            me: Me(id: who.id, name: who.name, admin: admin),
            language: settings.language,
            dnsZone: dns.activeZone,
          ).toJson(),
        );

      case ('GET', ['spaces']):
        return _json(req, {
          'spaces': [for (final s in store.listSpaces()) s.toJson()],
        });
      case ('POST', ['spaces']):
        _admin(admin);
        final b = await _readObject(req);
        final name = b['name'];
        if (name is! String) throw const ApiError(ErrorCode.badRequest, 'name: expected a string');
        final ex = b['exclusions'];
        if (ex != null && (ex is! List<Object?> || ex.any((e) => e is! String))) {
          throw const ApiError(ErrorCode.badRequest, 'exclusions: expected a list of strings');
        }
        final d = await store.createSpace(
          who,
          name: name,
          profile: Profile.parse(b['profile'] ?? 'minecraft'),
          exclusions: ex == null ? const [] : (ex as List<Object?>).cast<String>(),
        );
        return _json(req, d, status: 201);
      case ('GET', ['spaces', final id]):
        return _json(req, store.details(id));
      case ('PATCH', ['spaces', final id]):
        _admin(admin);
        return _json(req, await store.patchSpace(who, id, await _readObject(req)));
      case ('DELETE', ['spaces', final id]):
        _admin(admin);
        await store.deleteSpace(who, id);
        return _json(req, {'deleted': id});

      case ('GET', ['spaces', final id, 'generations']):
        final limit = min(_intParam(req, 'limit', min: 1) ?? 50, 500);
        return _json(req, store.history(id, before: _intParam(req, 'before'), limit: limit));
      case ('GET', ['spaces', final id, 'generations', final n]):
        return _generation(req, id, n == 'head' ? null : _genParam(n));
      case ('GET', ['spaces', final id, 'generations', final n, 'diff']):
        final limit = _intParam(req, 'limit', min: 1) ?? diffDefaultLimit;
        if (limit > 1000) {
          throw const ApiError(ErrorCode.badRequest, 'parameter limit: at most 1000');
        }
        return _json(req, (await store.diff(id, _genParam(n), limit: limit)).toJson());
      case ('GET', ['spaces', final id, 'generations', final n, 'zip']):
        return _zip(req, id, n == 'head' ? null : _genParam(n));
      case ('GET', ['spaces', final id, 'generations', final n, 'freed']):
        _admin(admin);
        final k = _genParam(n);
        return _json(req, {'n': k, 'bytes': await store.freedBy(id, k)});
      case ('DELETE', ['spaces', final id, 'generations', final n]):
        _admin(admin);
        await req.drain<void>();
        final r = await store.deleteGeneration(who, id, _genParam(n));
        return _json(req, {'deleted': r.deleted, 'bytes': r.bytes});
      case ('POST', ['spaces', final id, 'restore']):
        _admin(admin);
        final b = await _readObject(req);
        final g = b['generation'];
        if (g is! int) {
          throw const ApiError(ErrorCode.badRequest, 'generation: expected an integer');
        }
        final msg = b['message'];
        if (msg != null && msg is! String) {
          throw const ApiError(ErrorCode.badRequest, 'message: expected a string');
        }
        final s = await store.restore(who, id, g, message: msg as String? ?? '');
        return _json(req, s.toJson(), status: 201);
      case ('POST', ['spaces', final id, 'restore-file']):
        _admin(admin);
        final r = RestoreFileRequest.fromJson(await _readObject(req));
        return _json(req, (await store.restoreFile(who, id, r)).toJson(), status: 201);

      case ('POST', ['spaces', final id, 'gc', 'preview']):
        _admin(admin);
        final b = await _readObject(req, optional: true);
        final h = b['history'];
        return _json(
          req,
          (await store.gcPreview(
            keep: _keepParam(b),
            history: h == null ? null : validateSection('history', h),
            spaceId: id,
          )).toJson(),
        );
      case ('POST', ['spaces', final id, 'gc']):
        _admin(admin);
        final b = await _readObject(req, optional: true);
        return _json(req, (await store.gc(who, keep: _keepParam(b), spaceId: id)).toJson());
      case ('POST', ['gc', 'preview']):
        _admin(admin);
        final b = await _readObject(req, optional: true);
        final h = b['history'];
        return _json(
          req,
          (await store.gcPreview(
            keep: _keepParam(b),
            history: h == null ? null : validateSection('history', h),
          )).toJson(),
        );
      case ('POST', ['gc']):
        _admin(admin);
        final b = await _readObject(req, optional: true);
        return _json(req, (await store.gc(who, keep: _keepParam(b))).toJson());
      case ('GET', ['usage']):
        return _json(req, (await store.usage()).toJson());

      case ('POST', ['exclusions', 'test']):
        _admin(admin);
        final b = await _readObject(req);
        final path = b['path'];
        if (path is! String) {
          throw const ApiError(
            ErrorCode.badRequest,
            'path: expected a string',
            details: {'field': 'path'},
          );
        }
        final pats = b['patterns'];
        if (pats != null && (pats is! List<Object?> || pats.any((e) => e is! String))) {
          throw const ApiError(
            ErrorCode.badRequest,
            'patterns: expected a list of strings',
            details: {'field': 'patterns'},
          );
        }
        final sid = b['spaceId'];
        return _json(
          req,
          store
              .testExclusions(
                path: path,
                spaceId: sid is String ? sid : null,
                profile: b['profile'] == null ? null : Profile.parse(b['profile']),
                patterns: pats == null ? null : (pats as List<Object?>).cast<String>(),
              )
              .toJson(),
        );

      case ('GET', ['members']):
        _admin(admin);
        return _json(req, memberList().toJson());
      case ('PUT', ['members', final id, 'role']):
        _admin(admin);
        return _json(req, (await _setRole(who, id, await _readJson(req))).toJson());
      case ('POST', ['members', 'refresh']):
        _admin(admin);
        await req.drain<void>();
        await ztnet?.refreshNow();
        return _json(req, ztnetStatus().toJson());

      case ('GET', ['system']):
        _admin(admin);
        return _json(req, (await systemInfo()).toJson());

      case ('GET' || 'HEAD', ['blobs', final h]):
        return _getBlob(req, _hash(h));

      case ('POST', ['spaces', final id, 'pushes']):
        // A manifest body costs about four times its size in heap while it
        // is decoded (bytes, string, JSON maps, model): only [_beginGate]
        // bodies are read and decoded at once, so a few members pushing
        // together cannot exhaust the capped heap (see HubConfig.jsonLimit).
        // The idle timeout keeps a stalled client from holding a permit.
        final PushBegin b;
        await _beginGate.acquire();
        try {
          b = PushBegin.fromJson(
            await _readJson(req, limit: config.jsonLimit, idle: store.options.uploadIdle),
          );
        } finally {
          _beginGate.release();
        }
        return _json(
          req,
          (await store.begin(who, admin: admin, id: id, b: b)).toJson(),
          status: 201,
        );
      case ('PUT', ['pushes', final pid, 'blobs', final h]):
        final zstd = _zstd(req);
        final stored = await store.upload(
          who,
          pid,
          _hash(h),
          zstd ? req : _body(req),
          contentLength: _gzip(req) || zstd ? -1 : req.contentLength,
          zstd: zstd,
        );
        return _json(req, {'hash': h, 'stored': stored}, status: stored ? 201 : 200);
      case ('POST', ['pushes', final pid, 'commit']):
        await req.drain<void>();
        final (s, replay) = await store.commit(who, pid);
        return _json(req, {...s.toJson(), 'replay': replay});
      case ('DELETE', ['pushes', final pid]):
        await req.drain<void>();
        await store.abort(who, pid);
        return _json(req, {'aborted': pid});

      case ('POST', ['spaces', final id, 'lock']):
        final b = await _readObject(req, optional: true);
        final (grant, holder) = await store.acquire(
          who,
          admin: admin,
          id: id,
          info: _lockInfo(b['info']),
          force: b['force'] == true,
          expect: LockExpect.fromJson(b['expect']),
          ip: _remoteIp(req),
        );
        return _json(req, {...grant.toJson(), 'lock': holder.toJson()});
      case ('POST', ['spaces', final id, 'lock', 'heartbeat']):
        final b = await _readObject(req);
        final token = b['token'];
        if (token is! String) {
          throw const ApiError(ErrorCode.badRequest, 'token: expected a string');
        }
        final holder = await store.heartbeat(
          who,
          id,
          token,
          b['info'] == null ? null : _lockInfo(b['info']),
          ip: _remoteIp(req),
        );
        return _json(req, {
          'lock': holder.toJson(),
          'ttlMs': store.options.lockTtl.inMilliseconds,
          'heartbeatMs': store.options.heartbeat.inMilliseconds,
        });
      case ('DELETE', ['spaces', final id, 'lock']):
        final b = await _readObject(req, optional: true);
        final token = b['token'];
        if (token != null && token is! String) {
          throw const ApiError(ErrorCode.badRequest, 'token: expected a string');
        }
        await store.release(
          who,
          admin: admin,
          id: id,
          token: token as String?,
          force: b['force'] == true,
          expect: LockExpect.fromJson(b['expect']),
        );
        return _json(req, {'released': true});

      case ('GET', ['dl']):
        return _json(req, (await downloads.listing()).toJson());
      case ('POST', ['spaces', final id, 'lock', 'port-check']):
        await req.drain<void>();
        return _json(req, portChecks.restart(id).toJson());

      case ('GET', ['events']):
        final space = req.uri.queryParameters['space'];
        final types = _typesParam(req);
        final before = _intParam(req, 'before');
        if (before != null) {
          final limit = min(_intParam(req, 'limit', min: 1) ?? 100, 500);
          final r = await events.before(before, limit: limit, space: space, types: types);
          return _json(req, {
            'events': [for (final e in r.events) e.toJson()],
            'last': events.lastSeq,
            'oldest': events.oldestSeq,
            'more': r.more,
          });
        }
        final after = _intParam(req, 'after') ?? 0;
        final limit = min(_intParam(req, 'limit', min: 1) ?? 500, 1000);
        final list = events.after(after, limit: limit, space: space, types: types);
        return _json(req, {
          'events': [for (final e in list) e.toJson()],
          'last': events.lastSeq,
          'oldest': events.oldestSeq,
          'more': list.length >= limit,
        });
      case ('GET', ['events', 'stream']):
        return _stream(req);

      case ('GET', ['settings']):
        _admin(admin);
        return _json(req, store.hubSettings().toJson());
      case ('PATCH', ['settings', final section]):
        _admin(admin);
        final s = await store.patchSettings(who, section, await _readObject(req));
        return _json(req, s.toJson());
    }
    for (final r in apiRoutes.toList()) {
      if (await r(req, who, admin, p)) return;
    }
    throw const ApiError(ErrorCode.notFound, 'no such endpoint');
  }
}

int _genParam(String n) {
  final k = int.tryParse(n);
  if (k == null || k < 0 || '$k' != n) {
    throw const ApiError(ErrorCode.badRequest, 'invalid generation number');
  }
  return k;
}

/// `keep` of a cleanup: 1-10000 (B-GC-08); null if absent.
int? _keepParam(Map<String, Object?> b) {
  if (!b.containsKey('keep') || b['keep'] == null) return null;
  final k = b['keep'];
  if (k is! int || k < 1 || k > 10000) {
    throw const ApiError(
      ErrorCode.badRequest,
      'keep: must be an integer between 1 and 10000',
      details: {'field': 'keep'},
    );
  }
  return k;
}

Set<String>? _typesParam(HttpRequest req) {
  final v = req.uri.queryParameters['types'];
  if (v == null) return null;
  final t = {
    for (final s in v.split(','))
      if (s.trim().isNotEmpty) s.trim(),
  };
  return t.isEmpty ? null : t;
}

String? _hint(String? s) => s == null ? null : (s.length <= 4 ? s : s.substring(s.length - 4));
