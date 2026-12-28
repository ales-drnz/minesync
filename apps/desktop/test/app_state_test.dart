// The app state against the real in-process hub: first run, connection,
// live events, the hub going down and coming back.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/platform/platform.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:minesync_hub/minesync_hub.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support/app_harness.dart';

Future<void> until(bool Function() ok, {Duration max = const Duration(seconds: 10)}) async {
  final sw = Stopwatch()..start();
  while (!ok()) {
    if (sw.elapsed > max) throw TimeoutException('condizione non raggiunta');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late Directory tmp;
  late Hub hub;
  late AppState app;
  late int port;

  Future<void> bootHub() async {
    hub = await Hub.start(
      HubConfig(
        dataDir: '${tmp.path}/data',
        address: InternetAddress.loopbackIPv4,
        port: port,
        devUser: 'alice',
        admins: const ['alice'],
        keepAlive: const Duration(milliseconds: 200),
      ),
      log: (_) {},
    );
    port = hub.port;
  }

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('ms_app');
    port = 0;
    await bootHub();
    app = AppState(
      AppDeps(
        configDir: '${tmp.path}/config',
        platform: PlatformServices.inert(),
        pollEvery: const Duration(milliseconds: 300),
        retryEvery: const Duration(milliseconds: 200),
      ),
    );
  });

  tearDown(() async {
    app.dispose();
    await hub.close();
    tmp.deleteSync(recursive: true);
  });

  test('without hub: first run; link saved only if the hub answers', () async {
    await app.start();
    expect(app.route, isA<FirstRunRoute>());
    await expectLater(app.connectTo('127.0.0.1:1'), throwsA(isA<HubUnreachable>()));
    expect(AppConfig.load('${tmp.path}/config').hub, isNull);
    final info = await app.connectTo('127.0.0.1:$port');
    expect(info.me.name, 'alice');
    expect(app.connection, Connection.online);
    expect(app.route, isA<HomeRoute>());
    expect(AppConfig.load('${tmp.path}/config').hub, 'http://127.0.0.1:$port');
  });

  test('live events: a server created elsewhere shows up by itself', () async {
    await app.connectTo('127.0.0.1:$port');
    expect(app.spaces, isEmpty);
    final other = HubClient(Uri.parse('http://127.0.0.1:$port/'));
    addTearDown(other.close);
    await other.createSpace('Survival', Profile.minecraft);
    await until(() => app.spaces.isNotEmpty);
    expect(app.spaces.single.name, 'Survival');
    expect(app.events.first.type, 'space.create');
  });

  test('hub that goes down and comes back: offline, then online again by itself', () async {
    await app.connectTo('127.0.0.1:$port');
    await hub.close();
    await until(() => app.connection == Connection.offline);
    // it says when it tries again, and nothing while it tries
    await until(() => app.retryIn == 1);
    // too short to be sure to see it by looking now and then
    final trying = Completer<void>();
    void look() {
      if (app.retryIn == null && !trying.isCompleted) trying.complete();
    }

    app.addListener(look);
    look();
    await trying.future.timeout(const Duration(seconds: 15));
    app.removeListener(look);
    // same port: the listening socket may take a moment to be released
    for (var i = 0; ; i++) {
      try {
        await bootHub();
        break;
      } on SocketException {
        if (i > 50) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    await until(() => app.connection == Connection.online, max: const Duration(seconds: 15));
    expect(app.latencyMs, isNotNull);
  });

  test('theme and language preferences saved', () async {
    await app.setPref('reducedMotion', true);
    await app.setSizeStep(1);
    final again = AppState(
      AppDeps(configDir: '${tmp.path}/config', platform: PlatformServices.inert()),
    );
    addTearDown(again.dispose);
    expect(again.theme.reducedMotion, isTrue);
    expect(again.theme.sizeStep, 1);
  });

  test('all the activity: older pages read from the hub', () async {
    final other = HubClient(Uri.parse('http://127.0.0.1:$port/'));
    addTearDown(other.close);
    for (final n in ['Survival', 'Creativo', 'Avventura', 'Mondo 4', 'Mondo 5']) {
      await other.createSpace(n, Profile.minecraft);
    }
    await app.connectTo('127.0.0.1:$port');
    expect(app.events, hasLength(5));
    expect(app.olderEventsEnd, isTrue);
    // as if only the last two were in memory
    final recent = app.events.take(2).toList().reversed.toList();
    app.debugSet(events: recent, olderEnd: false);
    await app.loadOlderEvents(page: 2);
    expect([for (final e in app.events) e.seq], [5, 4, 3, 2]);
    expect(app.olderEventsEnd, isFalse);
    await app.loadOlderEvents(page: 2);
    expect([for (final e in app.events) e.seq], [5, 4, 3, 2, 1]);
    expect(app.olderEventsEnd, isTrue);
    // a new event goes on top, the old pages stay
    await other.createSpace('Nuovo', Profile.minecraft);
    await until(() => app.events.length == 6);
    expect(app.events.first.type, EventType.spaceCreate);
    expect(app.events.last.seq, 1);
  });

  test('port check with nobody hosting: hub refusal', () async {
    await app.connectTo('127.0.0.1:$port');
    final sp = await app.createSpace('Survival', Profile.minecraft);
    await expectLater(
      app.retryPortCheck(sp.id),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', ErrorCode.notLocked)),
    );
  });

  test('manual cleanup: preview and cleanup (admin), server settings', () async {
    await app.connectTo('127.0.0.1:$port');
    final sp = await app.createSpace('Survival', Profile.minecraft);
    final p = await app.gcPreview(20);
    expect(p.keep, 20);
    expect(p.spaces.single.id, sp.id);
    expect(p.bytes, 0);
    final r = await app.runGc(20);
    expect(r.generations, 0);
    await until(() => app.events.any((e) => e.type == EventType.gc));
    // effective server settings (factory defaults)
    await app.loadDetails(sp.id);
    expect(app.sessionSettings(sp.id).autosaveMinutes, 5);
  });

  group('interface size', () {
    /// How big the interface is at [step], as people see it.
    double shown(int step) => PixelGrid.forDpr(1, step: step).scale;

    test('chosen in an older version: the real size stays', () {
      expect(shown(AppState.sizeStepOf({})), 1);
      expect(shown(AppState.sizeStepOf({'sizeStep': 0})), 1);
      expect(shown(AppState.sizeStepOf({'sizeStep': 1})), 1.5);
      expect(shown(AppState.sizeStepOf({'sizeStep': 2})), 2);
    });

    test('five sizes, read again as they were chosen', () async {
      final s = testState();
      for (final (step, scale) in [(0, 1.0), (1, 1.25), (2, 1.5), (3, 1.75), (4, 2.0)]) {
        await s.setSizeStep(step);
        expect(s.theme.sizeStep, step);
        expect(shown(s.theme.sizeStep), scale);
      }
    });

    test('an older version finds a size it knows, never a bigger one', () async {
      final s = testState();
      for (final (step, old) in [(0, 0), (1, 0), (2, 1), (3, 1), (4, 2)]) {
        await s.setSizeStep(step);
        final saved = jsonDecode(jsonEncode(s.config.prefs)) as Map<String, Object?>;
        // as 0.1.8 reads it: `prefs['sizeStep'] as int?`, from 0 to 2
        expect(saved['sizeStep'] as int?, old);
      }
    });

    test('changed by an older version in between: the last choice wins', () async {
      final s = testState();
      await s.setSizeStep(3);
      s.config.prefs['sizeStep'] = 2;
      expect(shown(s.theme.sizeStep), 2);
      s.config.prefs['sizeStep'] = 0;
      expect(shown(s.theme.sizeStep), 1);
    });
  });
}
