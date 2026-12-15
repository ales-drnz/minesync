// The app update service against a local fake hub: signature, older
// versions, versions that already failed, the good path up to the restart,
// start marker.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/update/update_service.dart';
import 'package:minesync_launcher/update.dart';
import 'package:path/path.dart' as p;

const plat = 'test-x64';

/// Fake hub: serves [root] under /dl/ and remembers the requests.
Future<(HttpServer, List<String>)> serve(String root) async {
  final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final log = <String>[];
  s.listen((req) async {
    log.add(req.uri.path);
    final rel = req.uri.path.replaceFirst('/dl/', '');
    final f = File(p.joinAll([root, ...rel.split('/')]));
    if (req.uri.path.startsWith('/dl/') && f.existsSync()) {
      await req.response.addStream(f.openRead());
    } else {
      req.response.statusCode = 404;
    }
    await req.response.close();
  });
  return (s, log);
}

void main() {
  late Directory tmp;
  late String seed, pub, root, hubDir;
  late HttpServer server;
  late List<String> requests;
  late Uri hub;

  setUpAll(() async => (seed, pub) = await generateKeyPair());
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('ms_update');
    root = p.join(tmp.path, 'install');
    hubDir = p.join(tmp.path, 'hub');
    await Directory(root).create();
    await Install(root).writeState(InstallState(current: '0.1.0'));
    (server, requests) = await serve(hubDir);
    hub = Uri.parse('http://127.0.0.1:${server.port}');
  });
  tearDown(() async {
    await server.close(force: true);
    tmp.deleteSync(recursive: true);
  });

  Future<void> publish(String version, {String? key}) async {
    final src = Directory(p.join(tmp.path, 'bundle-$version'))..createSync();
    File(p.join(src.path, 'minesync_desktop')).writeAsStringSync('app $version');
    File(p.join(src.path, 'data', 'x.txt'))
      ..createSync(recursive: true)
      ..writeAsStringSync('dati');
    await packRelease(
      seedB64: key ?? seed,
      version: version,
      platform: plat,
      entrypoint: 'minesync_desktop',
      src: src.path,
      out: hubDir,
    );
  }

  final exits = <int>[];
  HubUpdateService service({Map<String, String>? env, String? key}) {
    exits.clear();
    return HubUpdateService(
      env: env ?? {'MINESYNC_ROOT': root, 'MINESYNC_VERSION': '0.1.0'},
      pubKey: key ?? pub,
      platform: plat,
      exit: exits.add,
      log: (_) {},
    );
  }

  bool archiveRequested() => requests.any((r) => r.endsWith('.tar.gz'));

  test('good path: downloads, verifies, ready, restart with 75', () async {
    await publish('0.2.0');
    final u = service();
    final seen = <(String?, String?)>[];
    u.addListener(() => seen.add((u.downloading, u.ready)));
    await u.check(hub);
    expect(u.ready, '0.2.0');
    // found (the dialog can open right away), downloaded, then ready
    expect(seen.first, ('0.2.0', null));
    expect(seen, contains(('0.2.0', '0.2.0')));
    expect(seen.last, (null, '0.2.0'));
    expect(u.downloading, isNull);
    expect(u.progress, isNull);
    expect(requests, contains('/dl/update/$plat/manifest.json'));
    expect(requests, contains('/dl/update/$plat/manifest.json.sig'));
    final s = await Install(root).readState();
    expect((s.current, s.pending), ('0.1.0', '0.2.0'));
    expect(
      File(p.join(Install(root).versionDir('0.2.0'), 'minesync_desktop')).readAsStringSync(),
      'app 0.2.0',
    );
    await u.restart();
    expect(exits, [75]);
  });

  test('wrong signature: no download, no state', () async {
    final (evil, _) = await generateKeyPair();
    await publish('0.2.0', key: evil);
    final u = service();
    await u.check(hub);
    expect(u.ready, isNull);
    expect(u.lastError, isA<SignatureException>());
    expect(archiveRequested(), isFalse);
    expect((await Install(root).readState()).pending, isNull);
    await u.restart();
    expect(exits, isEmpty);
  });

  test('older or equal version: rejected without downloading', () async {
    for (final v in ['0.0.9', '0.1.0']) {
      await publish(v);
      final u = service();
      await u.check(hub);
      expect(u.ready, isNull, reason: v);
      expect(archiveRequested(), isFalse, reason: v);
    }
  });

  test('version that already failed (bad): ignored', () async {
    await Install(root).writeState(InstallState(current: '0.1.0', bad: ['0.2.0']));
    await publish('0.2.0');
    final u = service();
    await u.check(hub);
    expect(u.ready, isNull);
    expect(archiveRequested(), isFalse);
  });

  test('pending already ready from before: no request to the hub', () async {
    await Install(root).writeState(InstallState(current: '0.1.0', pending: '0.3.0'));
    final u = service();
    await u.check(hub);
    expect(u.ready, '0.3.0');
    expect(requests, isEmpty);
  });

  test('without a launcher or an embedded key it does nothing', () async {
    await publish('0.2.0');
    for (final u in [service(env: const {}), service(key: '')]) {
      expect(u.managed, isFalse);
      await u.check(hub);
      expect(u.ready, isNull);
    }
    expect(requests, isEmpty);
  });

  test('hub with a path: the manifest is looked up under /dl/', () async {
    await publish('0.2.0');
    final u = service();
    await u.check(hub.replace(path: '/'));
    expect(u.ready, '0.2.0');
  });

  test('start marker: written with the version, only if the launcher asks', () async {
    final f = p.join(tmp.path, 'run', 'healthy-0.1.0');
    await markHealthy({'MINESYNC_HEALTH_FILE': f, 'MINESYNC_VERSION': '0.1.0'});
    expect(File(f).readAsStringSync(), '0.1.0');
    await markHealthy(const {});
  });

  test('started marker: its own file, so the launcher can tell the two phases apart', () async {
    final started = p.join(tmp.path, 'run', 'started-0.1.0');
    final healthy = p.join(tmp.path, 'run', 'healthy-0.1.0');
    final env = {
      'MINESYNC_STARTED_FILE': started,
      'MINESYNC_HEALTH_FILE': healthy,
      'MINESYNC_VERSION': '0.1.0',
    };
    await markStarted(env);
    expect(File(started).readAsStringSync(), '0.1.0');
    expect(File(healthy).existsSync(), isFalse);
    await markStarted(const {'MINESYNC_VERSION': '0.1.0'});
  });
}
