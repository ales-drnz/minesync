// The hub's HTTP server on dart:io (no shelf: it needs direct control of
// the request stream for backpressure, bufferOutput off for SSE and the
// response stream for Range).
//
// Every request goes through, in order: security headers, Host check (DNS
// rebinding), CSRF guard on state-changing requests, identity from the
// socket address, routing under /api/v1.
//
// This file starts and stops the hub; the way of a request is in server/.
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

part 'server/request.dart';
part 'server/routes.dart';
part 'server/blobs.dart';
part 'server/stream.dart';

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

  /// Request id: the client's one if valid, otherwise a new one.
  final _ridOf = Expando<String>('rid');
  final _ridRandom = Random.secure();

  /// Each space's head already encoded in JSON (and in gzip when
  /// needed): after every new head all connected clients request it.
  final _headBody = <String, _EncodedGen>{};

  /// Push begin bodies read and decoded at the same time.
  final _beginGate = Semaphore(2);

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
}

/// An HTTP server and the socket it listens on.
final class _Listener {
  const _Listener(this.http, this.socket);
  final HttpServer http;
  final ServerSocket socket;
}

/// ServerSocket that limits SO_RCVBUF on every accepted connection: dart:io
/// reads everything available from the socket (up to ~4 MiB) in one go, and
/// with kernel autotuning the body chunks grow with the sender's pace
/// (measured). A small receive buffer keeps chunks small and makes
/// backpressure work at a fine grain.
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
