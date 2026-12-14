// `hub healthcheck`: the check behind the Docker image's HEALTHCHECK.
import 'dart:io';

import 'package:minesync_hub/minesync_hub.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  HubConfig cfg(String addr) => HubConfig.fromEnv({'MINESYNC_ADDR': addr, 'MINESYNC_DATA': '/x'});

  test('on all addresses the loopback is queried, otherwise the listen one', () {
    expect(healthCheckAddress(cfg(':8084')), InternetAddress.loopbackIPv4);
    expect(healthCheckAddress(cfg('0.0.0.0:8084')), InternetAddress.loopbackIPv4);
    expect(healthCheckAddress(cfg('[::]:8084')), InternetAddress.loopbackIPv4);
    expect(healthCheckAddress(cfg('192.0.2.10:8084')).address, '192.0.2.10');
    expect(healthCheckAddress(cfg('[::1]:8084')).address, '::1');
  });

  test('a real hub without web UI is healthy (404 on /, no identity)', () async {
    final t = await TestHub.start();
    addTearDown(t.close);
    expect(await healthCheck(cfg('127.0.0.1:${t.hub.port}')), isNull);
    expect(await healthCheck(cfg(':${t.hub.port}')), isNull);
    // no member seen, no log line
    expect(t.hub.members.records, isEmpty);
    expect(t.logs.where((l) => !l.startsWith('hub: web')), isEmpty);
  });

  test('a 5xx or a closed port are not healthy', () async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => s.close(force: true));
    s.listen(
      (r) => r.response
        ..statusCode = 503
        ..close(),
    );
    expect(await healthCheck(cfg('127.0.0.1:${s.port}')), 'HTTP 503');

    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = free.port;
    await free.close();
    expect(await healthCheck(cfg('127.0.0.1:$port')), isNotNull);
  });

  test('a server that does not answer times out', () async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(s.close);
    s.listen((_) {}); // accepts and stays silent
    final r = await healthCheck(
      cfg('127.0.0.1:${s.port}'),
      timeout: const Duration(milliseconds: 300),
    );
    expect(r, contains('nessuna risposta'));
  });
}
