// «Continue in the background», then the final upload fails: a real session on a
// real hub that goes away, under the real app.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/dialogs/quit_dialog.dart';
import 'package:minesync_desktop/src/platform/platform.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:minesync_hub/minesync_hub.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_session/testing/fake_server.dart';

import 'support/app_harness.dart';
import 'support/dialog_fixtures.dart';
import 'support/finders.dart';
import 'support/modpack_fakes.dart';
import 'support/space_fakes.dart';

final class _Window implements WindowService {
  final log = <String>[];
  Future<bool> Function()? handler;
  @override
  set onCloseRequested(Future<bool> Function()? h) => handler = h;
  @override
  Future<void> minimize() async {}
  @override
  Future<void> toggleMaximize() async {}
  @override
  Future<void> hide() async => log.add('hide');
  @override
  Future<void> show() async => log.add('show');
  @override
  Future<void> startDragging() async {}
  @override
  Future<void> setMinimumSize(Size size) async {}
  @override
  Future<void> quitNow() async => log.add('quit');
}

void main() {
  setUpAll(loadFonts);
  testWidgets('the window comes back to say it, and only then the app closes', (t) async {
    // the session talks to a real hub
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    final tmp = Directory.systemTemp.createTempSync('ms_quit');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final inert = PlatformServices.inert();
    final window = _Window();
    final platform = PlatformServices(
      window: window,
      tray: inert.tray,
      notifications: inert.notifications,
      autostart: inert.autostart,
      updates: inert.updates,
    );
    late SessionController c;
    await t.runAsync(() async {
      final hub = await Hub.start(
        HubConfig(
          dataDir: '${tmp.path}/data',
          address: InternetAddress.loopbackIPv4,
          port: 0,
          devUser: 'alice',
          admins: const ['alice'],
          keepAlive: const Duration(milliseconds: 200),
        ),
        options: const StoreOptions(
          lockTtl: Duration(seconds: 3),
          heartbeat: Duration(milliseconds: 500),
        ),
        log: (_) {},
      );
      final client = HubClient(Uri.parse('http://127.0.0.1:${hub.port}/'));
      final space = (await client.createSpace('Survival', Profile.minecraft)).id;
      final f = '${tmp.path}/pc';
      for (final (n, v) in [
        ('server.jar', 'j'),
        ('world/level.dat', '0'),
        ('eula.txt', 'eula=true'),
      ]) {
        File('$f/$n')
          ..createSync(recursive: true)
          ..writeAsStringSync(v);
      }
      c = SessionController(
        client: client,
        space: space,
        name: 'Survival',
        folder: f,
        me: 'alice',
        env: SessionEnv(
          config: const SessionConfig(
            autosaveEvery: Duration(minutes: 10),
            emptyStopAfter: null,
            maxRestarts: 0,
            uploadRetry: Duration(milliseconds: 300),
          ),
          start: (cmd) async => FakeServer(cmd.workDir)..boot(),
          findJava: (_) async => const [JavaRuntime(path: '/x/java', major: 21, version: '21.0.5')],
          addresses: () async => ['192.0.2.10'],
        ),
      );
      unawaited(c.start());
      while (c.phase != SessionPhase.running) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await hub.close();
      File('$f/world/level.dat').writeAsStringSync('played');
    });
    final state = AppState(
      AppDeps(configDir: '${tmp.path}/config', platform: platform, modpack: fakeModpackEnv()),
    );
    useFakes(state);
    state
      ..debugSet(
        connection: Connection.online,
        hub: sampleHub(),
        latencyMs: 42,
        spaces: sampleSpaces(),
      )
      ..debugSetSession(c);
    addTearDown(state.dispose);
    await pumpApp(t, state, platform: platform);
    final answer = window.handler!();
    await settleDialog(t);
    await t.tap(find.bySemanticsLabel('Continua in background').first);
    await settleDialog(t);
    expect(await answer, isFalse);
    expect(window.log, ['show', 'hide']);
    for (var i = 0; i < 200 && c.active; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await settleDialog(t);
    expect(window.log, ['show', 'hide', 'show']);
    expect(find.byType(QuitDialog), findsOneWidget);
    expect(msText('Ultimo salvataggio non caricato'), findsOneWidget);
    await t.tap(msButton('Chiudi MineSync'));
    await settleDialog(t);
    expect(window.log, ['show', 'hide', 'show', 'quit']);
    // the limit of the shutdown is a timer of its own
    await t.pump(const Duration(minutes: 2));
  });
}
