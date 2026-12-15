// Hub configuration from the environment variables.
import 'dart:io';

import 'disk.dart';

/// Hub version (aligned with the repository's VERSION).
const String hubVersion = '0.1.8';

/// Limit of a push begin body, decompressed. The Docker image caps the
/// Dart old space at 256 MB (deploy/Dockerfile). Measured with an AOT
/// binary under that cap, a manifest body costs about four times its size
/// while decoded: 16 MiB peaks at ~155 MB, two of them at once at ~190 MB,
/// while 32 MiB already runs out of memory with two at once and 48 MiB
/// with one. 16 MiB, with at most two bodies decoded at once, leaves room
/// for the rest of the hub. It still fits ~150 000 small files, or ~80 GB
/// of chunked region files (an 8 GB world is ~2 MiB).
const int defaultJsonLimit = 16 << 20;

final class HubConfig {
  HubConfig({
    required this.dataDir,
    InternetAddress? address,
    this.port = 8084,
    this.admins = const [],
    this.dnsZone,
    this.dnsBind,
    this.allowedHosts = const [],
    this.maxUploads = 4,
    this.minFree,
    this.devUser,
    this.devUsers = const {},
    this.ztnetUrl,
    this.ztnetToken,
    this.ztnetNetwork,
    this.keepAlive = const Duration(seconds: 15),
    this.jsonLimit = defaultJsonLimit,
    this.exportIdle = const Duration(minutes: 2),
    this.receiveBuffer = 1 << 20,
    String? http,
    this.dnsAddr,
    this.dlDir,
    this.webDir,
    this.timeZone,
  }) : address = address ?? InternetAddress.anyIPv6,
       http = http ?? ':$port';

  /// Reads the configuration from [env]. Throws [FormatException] on invalid
  /// values.
  factory HubConfig.fromEnv(Map<String, String> env) {
    String? v(String k) {
      final s = env[k]?.trim();
      return s == null || s.isEmpty ? null : s;
    }

    List<String> list(String k) => [
      for (final s in (v(k) ?? '').split(','))
        if (s.trim().isNotEmpty) s.trim(),
    ];

    final http = v('MINESYNC_ADDR') ?? ':8084';
    final (addr, port) = parseListenAddress(http);
    final maxUp = int.tryParse(v('MINESYNC_MAX_UPLOADS') ?? '4');
    if (maxUp == null || maxUp < 1) {
      throw const FormatException('MINESYNC_MAX_UPLOADS: expected an integer >= 1');
    }
    final minFree = v('MINESYNC_MIN_FREE');
    final rcv = v('MINESYNC_RCVBUF');
    final zone = v('MINESYNC_DNS_ZONE')?.toLowerCase();
    final dnsAddr = v('MINESYNC_DNS_ADDR');
    (InternetAddress, int)? dnsBind;
    if (zone != null && dnsAddr?.toLowerCase() != 'off') {
      try {
        dnsBind = parseListenAddress(dnsAddr ?? ':53');
      } on FormatException catch (e) {
        throw FormatException('MINESYNC_DNS_ADDR: ${e.message}');
      }
    }
    final devUser = v('MINESYNC_DEV_USER');
    final devUsersRaw = v('MINESYNC_DEV_USERS');
    final devUsers = devUsersRaw == null ? const <String, String>{} : parseDevUsers(devUsersRaw);
    if (devUsersRaw != null) {
      if (devUser != null) {
        throw const FormatException(
          'MINESYNC_DEV_USERS and MINESYNC_DEV_USER are mutually exclusive',
        );
      }
      if (!addr.isLoopback) {
        throw FormatException('MINESYNC_DEV_USERS: MINESYNC_ADDR must be loopback, not $http');
      }
      if (addr.type != InternetAddressType.IPv4) {
        throw const FormatException('MINESYNC_DEV_USERS: MINESYNC_ADDR must be an IPv4 127.x.y.z');
      }
    }
    return HubConfig(
      dataDir: v('MINESYNC_DATA') ?? '/data',
      address: addr,
      port: port,
      admins: list('MINESYNC_ADMINS'),
      dnsZone: zone,
      dnsBind: dnsBind,
      allowedHosts: list('MINESYNC_HOSTS'),
      maxUploads: maxUp,
      minFree: minFree == null ? null : parseBytes(minFree),
      devUser: devUser,
      devUsers: devUsers,
      ztnetUrl: v('ZTNET_URL'),
      ztnetToken: v('ZTNET_API_TOKEN'),
      ztnetNetwork: v('ZTNET_NETWORK_ID'),
      receiveBuffer: rcv == null ? 1 << 20 : parseBytes(rcv),
      http: http,
      dnsAddr: v('MINESYNC_DNS_ADDR'),
      dlDir: v('MINESYNC_DL'),
      webDir: v('MINESYNC_WEB'),
      timeZone: v('TZ'),
    );
  }

  final String dataDir;
  final InternetAddress address;
  final int port;

  /// Names or node ids of the admins (MINESYNC_ADMINS).
  final List<String> admins;

  /// The hub's DNS zone: names `<x>.<zone>` are allowed hosts.
  final String? dnsZone;

  /// Where the DNS server listens (MINESYNC_DNS_ADDR, `:53` if there is a
  /// zone); null = DNS off (`off` or no zone).
  final (InternetAddress, int)? dnsBind;

  /// Other allowed hosts (MINESYNC_HOSTS).
  final List<String> allowedHosts;

  /// Blob uploads that read the body in parallel.
  final int maxUploads;

  /// Explicit free-space threshold (MINESYNC_MIN_FREE).
  final int? minFree;
  final String? devUser;

  /// MINESYNC_DEV_USERS: loopback address -> name, one development player
  /// per address (empty = off).
  final Map<String, String> devUsers;
  final String? ztnetUrl;
  final String? ztnetToken;
  final String? ztnetNetwork;

  /// Keep-alive comments on the SSE streams.
  final Duration keepAlive;

  /// Limit of the JSON bodies (decompressed). See [defaultJsonLimit].
  final int jsonLimit;

  /// How long a ZIP export may stall (the client stops reading) before the
  /// hub closes the connection and releases the blobs protected from the GC.
  final Duration exportIdle;

  /// SO_RCVBUF of accepted connections, in bytes (0 = kernel's choice).
  /// Keeps small the chunks an upload body arrives in.
  final int receiveBuffer;

  /// MINESYNC_ADDR as written (e.g. `:8084`), for Admin > System.
  final String http;

  /// MINESYNC_DNS_ADDR as written (`off` turns it off); null = default `:53`
  /// if there is a zone. Used by the DNS server.
  final String? dnsAddr;

  /// MINESYNC_DL: folder of the downloads and updates.
  final String? dlDir;

  /// MINESYNC_WEB: build of the web interface.
  final String? webDir;

  /// TZ.
  final String? timeZone;

  bool get hasZtnet => ztnetUrl != null && ztnetToken != null && ztnetNetwork != null;
}

/// `:8084`, `0.0.0.0:8084`, `[::1]:8084`, `127.0.0.1:9000`.
(InternetAddress, int) parseListenAddress(String s) {
  final i = s.lastIndexOf(':');
  if (i < 0) throw FormatException('MINESYNC_ADDR invalid: $s');
  var host = s.substring(0, i);
  final port = int.tryParse(s.substring(i + 1));
  if (port == null || port < 0 || port > 65535) {
    throw FormatException('MINESYNC_ADDR: invalid port in $s');
  }
  if (host.startsWith('[') && host.endsWith(']')) host = host.substring(1, host.length - 1);
  if (host.isEmpty) return (InternetAddress.anyIPv6, port);
  final a = InternetAddress.tryParse(host);
  if (a == null) throw FormatException('MINESYNC_ADDR: expected an IP address, not $host');
  return (a, port);
}

/// `127.0.0.1=alice,127.0.0.2=bob` -> {address: name}. Only IPv4 loopback
/// addresses, with no duplicate addresses or names.
Map<String, String> parseDevUsers(String s) {
  final out = <String, String>{};
  final names = <String>{};
  for (final part in s.split(',')) {
    final p = part.trim();
    if (p.isEmpty) continue;
    final eq = p.indexOf('=');
    final ip = eq < 0 ? '' : p.substring(0, eq).trim();
    final name = eq < 0 ? '' : p.substring(eq + 1).trim();
    if (ip.isEmpty || name.isEmpty) {
      throw FormatException('MINESYNC_DEV_USERS: expected address=name, not $p');
    }
    final a = InternetAddress.tryParse(ip);
    if (a == null || a.type != InternetAddressType.IPv4 || !a.isLoopback) {
      throw FormatException('MINESYNC_DEV_USERS: $ip is not a loopback address 127.x.y.z');
    }
    if (out.containsKey(a.address)) {
      throw FormatException('MINESYNC_DEV_USERS: repeated address $ip');
    }
    if (!names.add(name.toLowerCase())) {
      throw FormatException('MINESYNC_DEV_USERS: repeated name $name');
    }
    out[a.address] = name;
  }
  if (out.isEmpty) throw const FormatException('MINESYNC_DEV_USERS: empty list');
  return out;
}
