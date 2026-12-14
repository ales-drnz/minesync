// Health check for the Docker image's HEALTHCHECK: the image is distroless
// (no shell or curl), so the hub binary itself queries itself (`hub
// healthcheck`).
import 'dart:async';
import 'dart:io';

import 'config.dart';

/// The address to query for [config]: the listen one, or the IPv4 loopback
/// if the hub listens on all addresses (the socket is dual-stack).
InternetAddress healthCheckAddress(HubConfig config) {
  final a = config.address;
  return a.rawAddress.every((b) => b == 0) ? InternetAddress.loopbackIPv4 : a;
}

/// A GET of `/` to the hub: any HTTP response below 500 means it answers.
/// `/` (web UI or 404) does not ask for identity, so the check does not
/// query ZTNET, does not mark any member as seen and writes no log.
/// Returns the failure reason, or null if the hub is healthy.
Future<String?> healthCheck(
  HubConfig config, {
  Duration timeout = const Duration(seconds: 4),
}) async {
  final addr = healthCheckAddress(config);
  final host = addr.type == InternetAddressType.IPv6 ? '[${addr.address}]' : addr.address;
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.get(addr.address, config.port, '/').timeout(timeout);
    // a literal IP is always an allowed host
    req.headers.host = host;
    req.headers.port = config.port;
    final res = await req.close().timeout(timeout);
    await res.drain<void>().timeout(timeout);
    return res.statusCode < 500 ? null : 'HTTP ${res.statusCode}';
  } on TimeoutException {
    return 'nessuna risposta da $host:${config.port} entro ${timeout.inSeconds} s';
  } on Object catch (e) {
    return '$host:${config.port}: $e';
  } finally {
    client.close(force: true);
  }
}
