// The hub's HTTP server on dart:io (no shelf: it needs direct control of
// the request stream for backpressure, bufferOutput off for SSE and the
// response stream for Range).
//
// Every request goes through, in order: security headers, Host check (DNS
// rebinding), CSRF guard on state-changing requests, identity from the
// socket address, routing under /api/v1.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ms_core/ms_core.dart' show BlobCoding, compressIfWorth, gzipMaxBlob, gzipMinBlob;
import 'package:ms_protocol/ms_protocol.dart';

import 'blobs.dart';
import 'clock.dart';
import 'config.dart';
import 'disk.dart';
import 'downloads.dart';
import 'events.dart';
import 'members.dart';
import 'mutex.dart';
import 'port_check.dart';
import 'settings.dart';
import 'meta/meta.dart';
import 'meta/pack.dart';
import 'store.dart';
import 'system.dart';
import 'web_static.dart';

const _apiBase = ['api', 'v1'];

const _smallJson = 1 << 20;

/// From how many bytes a generation is sent compressed.
const _gzipFrom = 64 << 10;

/// A generation already encoded.
final class _EncodedGen {
  _EncodedGen(this.n, this.digest, this.json);
  final int n;
  final String digest;
  final List<int> json;
  List<int>? gz;

  String get etag => '"$n-$digest"';
}

/// Endpoint added by another part of the hub under /api/v1: it receives the
/// segments after `api/v1`; returns true if it replied. The guards (Host,
/// CSRF, identity) have already passed; a thrown [ApiError] becomes the error
/// response.
typedef ApiRoute =
    Future<bool> Function(HttpRequest req, Identity who, bool admin, List<String> segs);

/// Handler for a path outside /api/v1 (web interface, /dl): runs after the
/// security headers, the Host check and the CSRF guard, without identity (use
/// [Hub.identify] if needed). Returns true if it replied.
typedef RawRoute = Future<bool> Function(HttpRequest req);

/// The running hub.
final class Hub {
  Hub._(
    this.config,
    this.store,
    this.events,
    this.members,
    this._resolver,
    this._servers,
    this._log,
    this.dns,
    this.extras,
    this.startedAt,
  );

  /// Opens /data, loads the state and starts listening.
  static Future<Hub> start(
    HubConfig config, {
    IdentityResolver? resolver,
    Clock? clock,
    DiskProbe? disk,
    StoreOptions? options,
    void Function(String)? log,
    PortConnector? portConnector,
  }) async {
    final c = clock ?? SystemClock();
    final lg = log ?? (String m) => stderr.writeln(m);
    final root = config.dataDir;
    await Directory(root).create(recursive: true);
    final events = EventLog('$root/events', clock: c);
    await events.open();
    final dns = DnsRuntime(
      zone: config.dnsZone,
      addr: config.dnsAddr ?? (config.dnsZone == null ? null : ':53'),
    );
    final extras = HubExtras();
    final blobs = BlobStore(root, maxUploads: config.maxUploads);
    final swept = await blobs.open();
    if (swept > 0) lg('hub: removed $swept interrupted uploads from tmp/');
    final store = HubStore(
      root: root,
      clock: c,
      events: events,
      blobs: blobs,
      disk: disk ?? systemDiskProbe,
      options: options ?? StoreOptions(minFreeOverride: config.minFree),
      dns: dns,
      extras: extras,
      log: lg,
    );
    await store.open();
    // world, players, mods and sessions from the head blobs
    final world = WorldExtras(
      store,
      events,
      sessionsKept: () => store.settings.sessionsKept,
      log: lg,
    );
    store
      ..worldChipOf = world.chip
      ..worldPendingOf = world.pending
      ..lastSessionOf = world.lastSession;
    await world.open();
    final members = Members('$root/members.json', admins: config.admins, clock: c, log: lg);
    await members.load();
    final res = resolver ?? defaultResolver(config, c, lg);
    final ss = await ServerSocket.bind(config.address, config.port, v6Only: false);
    final sockets = [ss];
    // MINESYNC_DEV_USERS: one socket per loopback address, on the same port,
    // to know which address the client connected to
    for (final ip in config.devUsers.keys) {
      final a = InternetAddress(ip);
      if (a.address == canonicalIp(ss.address)) continue;
      try {
        sockets.add(await ServerSocket.bind(a, ss.port));
      } on Object {
        for (final s in sockets) {
          await s.close();
        }
        rethrow;
      }
    }
    final servers = [
      for (final s in sockets)
        _Listener(
          HttpServer.listenOn(
            config.receiveBuffer > 0 ? _TunedServerSocket(s, config.receiveBuffer) : s,
          )..idleTimeout = const Duration(seconds: 120),
          s,
        ),
    ];
    if (config.devUsers.isNotEmpty) {
      lg(
        'hub: development users ${[for (final e in config.devUsers.entries) '${e.value}@${e.key}'].join(', ')} '
        '(port ${ss.port}, loopback only)',
      );
    }
    final hub = Hub._(config, store, events, members, res, servers, lg, dns, extras, c.wallMs());
    // web UI, /dl and port check
    hub.web = await _loadWeb(config.webDir, lg);
    hub.downloads = Downloads(config.dlDir);
    hub.portChecks = PortChecker(
      clock: c,
      locks: store.lockStates,
      lockTtl: store.options.lockTtl,
      connect: portConnector,
      enabled: (id) => store.effectiveSettingsOf(id).sections.sessions.portTest,
      publish: (id, data) => events.publish('port', space: id, data: data),
    )..start();
    hub._world = world;
    // players' pack from the HEAD's minesync-pack.json
    final pack = hub.packs = PackRoutes(store, log: lg, idle: config.exportIdle);
    hub.apiRoutes.add(pack.handle);
    // a deleted space's plans would otherwise stay in the cache until
    // pushed out by others
    events.live.where((e) => e.type == EventType.spaceDelete && e.space != null).listen((e) {
      pack.forget(e.space!);
    });
    hub._wire();
    hub._listen();
    return hub;
  }

  /// Resolver from the environment variables: development identity
  /// (loopback only) and/or ZTNET. With neither, nobody is recognized.
  static IdentityResolver defaultResolver(
    HubConfig config,
    Clock clock,
    void Function(String) log,
  ) {
    final list = <IdentityResolver>[
      if (config.devUser != null) DevResolver(config.devUser!),
      if (config.devUsers.isNotEmpty) DevUsersResolver(config.devUsers),
      if (config.hasZtnet)
        ZtnetResolver.http(
          url: config.ztnetUrl!,
          token: config.ztnetToken!,
          networkId: config.ztnetNetwork!,
          clock: clock,
          log: log,
        ),
    ];
    if (list.isEmpty) {
      log('hub: neither ZTNET nor MINESYNC_DEV_USER(S) configured: nobody can get in');
    }
    return ChainResolver(list);
  }

  final HubConfig config;
  final HubStore store;
  final EventLog events;
  final Members members;
  final IdentityResolver _resolver;

  /// The servers listening: the MINESYNC_ADDR one and, with
  /// MINESYNC_DEV_USERS, one for every other loopback address.
  final List<_Listener> _servers;

  /// Address of the socket that accepted the request.
  final _localOf = Expando<InternetAddress>('local');
  final void Function(String) _log;
  final _sse = <HttpResponse>{};

  // downloaded-blob compressions in progress: beyond that, the blob is sent
  // as is instead of queueing (a NAS CPU must not slow down the local net)
  var _gzipping = 0;
  static const _gzipSlots = 2;

  /// State of the built-in DNS: set by the DNS server.
  final DnsRuntime dns;

  /// Data of /dl and of the web build: set by the respective handlers.
  final HubExtras extras;

  /// Hub start time (wall clock).
  final int startedAt;

  /// Extra endpoints under /api/v1, tried in order after the hub's own.
  final apiRoutes = <ApiRoute>[];

  /// Handlers for paths outside /api/v1, tried in order.
  final rawRoutes = <RawRoute>[];

  /// The ZTNET resolver, if configured.
  ZtnetResolver? get ztnet => findZtnet(_resolver);

  late final WorldExtras _world;

  /// The player pack routes.
  late final PackRoutes packs;

  /// World, players, mods, sessions and statistics.
  WorldExtras get world => _world;
  Timer? _keepAlive;
  bool _closing = false;

  int get port => _servers.first.http.port;

  /// Settings applied live and ZTNET state in the events.
  void _wire() {
    void apply(Settings s) {
      final z = ztnet;
      if (z == null) return;
      final m = s.members;
      z
        ..ttl = Duration(seconds: m.refreshSeconds)
        ..grace = Duration(hours: m.trustHours);
    }

    store.settingsListeners.add(apply);
    apply(store.settings);
    ztnet?.onChange = (down, error) =>
        events.publish(EventType.ztnet, data: {'state': down ? 'error' : 'ok', 'error': ?error});
    final w = web;
    extras
      ..updates = downloads.updates
      ..webBuild = () => w?.buildId;
  }

  /// In-memory hub_web build (MINESYNC_WEB), or null.
  WebStatic? web;
  late final Downloads downloads;
  late final PortChecker portChecks;

  static Future<WebStatic?> _loadWeb(String? dir, void Function(String) log) async {
    if (dir == null) return null;
    try {
      final w = await WebStatic.load(dir);
      log('hub: web UI ${w.buildId} from $dir (${w.fileCount} files, ${w.bytes >> 10} KiB)');
      return w;
    } on Object catch (e) {
      log('hub: MINESYNC_WEB not loaded: $e');
      return null;
    }
  }

  Future<Identity?> _identify(HttpRequest req) async {
    final remote = req.connectionInfo?.remoteAddress;
    return remote == null ? null : _resolver.resolve(remote, local: _localOf[req]);
  }

  void _listen() {
    _keepAlive = Timer.periodic(config.keepAlive, (_) => _broadcast(': ka\n\n'));
    for (final l in _servers) {
      l.http.listen((req) {
        _localOf[req] = l.socket.address;
        _handle(req).catchError((Object e, StackTrace st) {
          _log('hub: ${req.method} ${req.uri.path}: $e\n$st');
          try {
            req.response.close().ignore();
          } catch (_) {
            // response already closed
          }
        });
      });
    }
  }

  /// Clean shutdown: no new connections, SSE streams closed, state saved
  /// to disk.
  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    _keepAlive?.cancel();
    await portChecks.close();
    for (final r in _sse.toList()) {
      try {
        await r.close();
      } catch (_) {
        // client already gone
      }
    }
    _sse.clear();
    for (final l in _servers) {
      await l.http.close(force: true);
      // HttpServer.listenOn does not close the socket by itself
      await l.socket.close();
    }
    await _world.close();
    await store.close();
    await members.flush();
    await events.close();
  }

  // ---------------------------------------------------------------- guards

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

  static bool _changesState(String m) => m == 'POST' || m == 'PUT' || m == 'PATCH' || m == 'DELETE';

  // ---------------------------------------------------------------- request

  /// Request id: the client's one if valid, otherwise a new one.
  final _ridOf = Expando<String>('rid');
  final _ridRandom = Random.secure();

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

  /// Error response in the API's shape (for [rawRoutes]).
  Future<void> sendError(HttpRequest req, ApiError e) => _error(req, e);

  /// JSON object body within [limit] bytes (for [apiRoutes]).
  Future<Map<String, Object?>> readObject(
    HttpRequest req, {
    int limit = _smallJson,
    bool optional = false,
  }) => _readObject(req, limit: limit, optional: optional);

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

  static bool _accepts(HttpRequest req, String coding) =>
      (req.headers[HttpHeaders.acceptEncodingHeader] ?? const [])
          .expand((v) => v.split(','))
          .map((v) => v.split(';').first.trim().toLowerCase())
          .contains(coding);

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

  /// `info` of a lock request. The port is checked here and not in
  /// LockInfo.fromJson, which also reads lock.json files and hub responses
  /// written before the check existed.
  static LockInfo _lockInfo(Object? j) {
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

  static int? _intParam(HttpRequest req, String k, {int min = 0}) {
    final v = req.uri.queryParameters[k];
    if (v == null) return null;
    final n = int.tryParse(v);
    if (n == null || n < min) throw ApiError(ErrorCode.badRequest, 'parameter $k: invalid value');
    return n;
  }

  static String _hash(String h) =>
      isHash(h) ? h : throw const ApiError(ErrorCode.badRequest, 'invalid blob hash');

  /// Address of the caller's socket, in canonical form.
  static String? _remoteIp(HttpRequest req) {
    final a = req.connectionInfo?.remoteAddress;
    return a == null ? null : canonicalIp(a);
  }

  static void _admin(bool admin) {
    if (!admin) throw const ApiError(ErrorCode.forbidden, 'admin only');
  }

  // ---------------------------------------------------------------- routing

  static int _genParam(String n) {
    final k = int.tryParse(n);
    if (k == null || k < 0 || '$k' != n) {
      throw const ApiError(ErrorCode.badRequest, 'invalid generation number');
    }
    return k;
  }

  /// `keep` of a cleanup: 1-10000 (B-GC-08); null if absent.
  static int? _keepParam(Map<String, Object?> b) {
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

  static Set<String>? _typesParam(HttpRequest req) {
    final v = req.uri.queryParameters['types'];
    if (v == null) return null;
    final t = {
      for (final s in v.split(','))
        if (s.trim().isNotEmpty) s.trim(),
    };
    return t.isEmpty ? null : t;
  }

  static String? _hint(String? s) =>
      s == null ? null : (s.length <= 4 ? s : s.substring(s.length - 4));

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

  /// Each space's head already encoded in JSON (and in gzip when
  /// needed): after every new head all connected clients request it.
  final _headBody = <String, _EncodedGen>{};

  /// Push begin bodies read and decoded at the same time.
  final _beginGate = Semaphore(2);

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

  // ---------------------------------------------------------------- blob

  Future<void> _getBlob(HttpRequest req, String h) async {
    final res = req.response;
    final blobs = store.blobs;
    final range = req.headers.value(HttpHeaders.rangeHeader);
    final zstdStored = blobs.isZstd(h);
    res.headers
      ..set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..set(HttpHeaders.varyHeader, 'Accept-Encoding')
      ..contentType = ContentType.binary;
    // a zstd blob goes out as it is stored to whoever accepts it: no work
    if (zstdStored && range == null && _accepts(req, BlobCoding.zstd.header)) {
      final f = File(blobs.zstPathOf(h));
      final int zlen;
      try {
        zlen = await f.length();
      } on FileSystemException {
        throw ApiError(ErrorCode.notFound, 'blob $h: not found');
      }
      res
        ..headers.set(HttpHeaders.contentEncodingHeader, BlobCoding.zstd.header)
        ..contentLength = zlen;
      if (req.method == 'HEAD') return res.close();
      await res.addStream(f.openRead());
      return res.close();
    }
    // otherwise the decoded bytes: from the raw file, or the zstd blob
    // decoded whole (at most one chunk)
    final f = File(blobs.pathOf(h));
    Uint8List? decoded;
    final int len;
    try {
      if (zstdStored) {
        decoded = await blobs.readRaw(h);
        len = decoded.length;
      } else {
        len = await f.length();
      }
    } on FileSystemException {
      throw ApiError(ErrorCode.notFound, 'blob $h: not found');
    }
    var start = 0, end = len - 1; // inclusive bounds
    if (range != null) {
      final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range.trim());
      var ok = m != null && (m[1]!.isNotEmpty || m[2]!.isNotEmpty);
      if (ok) {
        if (m[1]!.isEmpty) {
          start = max(0, len - int.parse(m[2]!)); // suffix: last n bytes
        } else {
          start = int.parse(m[1]!);
          if (m[2]!.isNotEmpty) end = min(int.parse(m[2]!), len - 1);
        }
        ok = start < len && start <= end;
      }
      if (!ok) {
        res
          ..statusCode = HttpStatus.requestedRangeNotSatisfiable
          ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */$len');
        return res.close();
      }
      res
        ..statusCode = HttpStatus.partialContent
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$len');
    }
    // a blob stored raw (before 0.1.8) is compressed on the way out while a
    // slot is free: zstd for clients from 0.1.8, gzip for older ones
    final coding = _accepts(req, BlobCoding.zstd.header)
        ? BlobCoding.zstd
        : _accepts(req, 'gzip')
        ? BlobCoding.gzip
        : null;
    if (req.method == 'GET' &&
        range == null &&
        coding != null &&
        len >= gzipMinBlob &&
        len <= gzipMaxBlob &&
        _gzipping < _gzipSlots) {
      _gzipping++;
      final Uint8List raw;
      final Uint8List? z;
      try {
        raw = decoded ?? await f.readAsBytes();
        z = await compressIfWorth(raw, coding);
      } finally {
        _gzipping--;
      }
      if (z != null) res.headers.set(HttpHeaders.contentEncodingHeader, coding.header);
      final body = z ?? raw;
      res.contentLength = body.length;
      res.add(body);
      return res.close();
    }
    res.contentLength = end - start + 1;
    if (req.method == 'HEAD' || len == 0) return res.close();
    if (decoded != null) {
      res.add(Uint8List.sublistView(decoded, start, end + 1));
      return res.close();
    }
    // openRead reads in 64 KiB blocks and addStream respects the socket's
    // backpressure: memory does not grow with the blob
    await res.addStream(f.openRead(start, end + 1));
    await res.close();
  }

  // ---------------------------------------------------------------- SSE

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

  static String _frame(HubEvent e) =>
      'id: ${e.seq}\nevent: ${e.type}\ndata: ${jsonEncode(e.toJson())}\n\n';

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

/// ServerSocket that limits SO_RCVBUF on every accepted connection: dart:io
/// reads everything available from the socket (up to ~4 MiB) in one go, and
/// with kernel autotuning the body chunks grow with the sender's pace
/// (measured). A small receive buffer keeps chunks small and makes
/// backpressure work at a fine grain.
/// An HTTP server and the socket it listens on.
final class _Listener {
  const _Listener(this.http, this.socket);
  final HttpServer http;
  final ServerSocket socket;
}

final class _TunedServerSocket extends StreamView<Socket> implements ServerSocket {
  _TunedServerSocket(this._ss, int bytes)
    : super(
        _ss.map((s) {
          // SOL_SOCKET = 1, SO_RCVBUF = 8 on Linux (asm-generic, x86_64 and
          // arm64)
          if (Platform.isLinux) {
            final v = ByteData(4)..setInt32(0, bytes, Endian.host);
            s.setRawOption(RawSocketOption(1, 8, v.buffer.asUint8List()));
          }
          return s;
        }),
      );
  final ServerSocket _ss;

  @override
  InternetAddress get address => _ss.address;

  @override
  int get port => _ss.port;

  @override
  Future<ServerSocket> close() => _ss.close();
}
