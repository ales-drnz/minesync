// The app session against the real in-process hub, with the fake Minecraft
// server: EULA asked of the user, start, players, saving, stop, conflict
// with local changes (hub version or mine), missing Java, start from
// AppState.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/l10n/l10n.dart';
import 'package:minesync_desktop/src/platform/platform.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:minesync_hub/minesync_hub.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_session/ms_session.dart';
import 'package:ms_session/testing/fake_server.dart';

Future<void> until(bool Function() ok, {Duration max = const Duration(seconds: 15)}) async {
  final sw = Stopwatch()..start();
  while (!ok()) {
    if (sw.elapsed > max) throw TimeoutException('condizione non raggiunta');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

const _config = SessionConfig(
  autosaveEvery: Duration(minutes: 10),
  emptyStopAfter: null,
  maxRestarts: 1,
  flushWait: Duration(seconds: 2),
  quietStable: Duration(milliseconds: 50),
  quietCap: Duration(seconds: 1),
);

void main() {
  late Directory tmp;
  late Hub hub;
  late HubClient client;
  late String space;
  late List<FakeServer> servers;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('ms_app_session');
    hub = await Hub.start(
      HubConfig(
        dataDir: '${tmp.path}/data',
        address: InternetAddress.loopbackIPv4,
        port: 0,
        devUser: 'alice',
        admins: const ['alice'],
        keepAlive: const Duration(milliseconds: 200),
      ),
      // short locks: with the hub down the final upload retries until the lock
      // expires (S4), and 90 s would be too much for a test
      options: const StoreOptions(lockTtl: Duration(seconds: 8), heartbeat: Duration(seconds: 1)),
      log: (_) {},
    );
    client = HubClient(Uri.parse('http://127.0.0.1:${hub.port}/'));
    space = (await client.createSpace('Survival', Profile.minecraft)).id;
    servers = [];
  });

  tearDown(() async {
    client.close(force: true);
    await hub.close();
    tmp.deleteSync(recursive: true);
  });

  String dir(String name) => '${tmp.path}/$name';

  void put(String folder, String rel, String content) => File('$folder/$rel')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  SessionEnv env({
    List<JavaRuntime> javas = const [JavaRuntime(path: '/x/java', major: 21, version: '21.0.5')],
  }) => SessionEnv(
    config: _config,
    start: (cmd) async {
      final s = FakeServer(cmd.workDir)..boot();
      servers.add(s);
      return s;
    },
    findJava: (_) async => javas,
    addresses: () async => ['192.0.2.10'],
  );

  SessionController controller(String folder, {SessionEnv? e}) {
    final c = SessionController(
      client: client,
      space: space,
      name: 'Survival',
      folder: folder,
      env: e ?? env(),
      me: 'alice',
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> pushFrom(String folder, {String message = ''}) async {
    final lock = await client.acquireLock(space, const LockInfo(client: 'test'));
    try {
      await SyncEngine(client, space, folder).push(lock: lock, message: message);
    } finally {
      await client.releaseLock(space, lock.token);
    }
  }

  test('force and play: the other\'s lock is freed without a fake game', () async {
    final f = dir('pc');
    put(f, 'server.jar', 'jar');
    put(f, 'world/level.dat', 'world 0');
    put(f, 'eula.txt', 'eula=true');
    // another session holds the server
    await client.acquireLock(space, const LockInfo(client: 'test', action: 'play'));
    final before = (await client.events()).length;
    final c = controller(f);
    unawaited(c.start(force: true));
    await until(() => c.phase == SessionPhase.running);
    final evs = (await client.events()).skip(before).toList();
    // then the first upload of the new folder
    expect([for (final e in evs.where((e) => e.type != EventType.port)) e.type].take(2), [
      EventType.force,
      EventType.lock,
    ]);
    expect(evs.first.data['from'], 'alice');
    expect(evs.first.data['released'], true);
    expect(evs.where((e) => e.type == EventType.unlock), isEmpty, reason: 'no 0 s game');
    await c.send('stop');
    await c.done;
  });

  test('full session: EULA asked, start, players, save now, clean stop', () async {
    final f = dir('pc');
    put(f, 'server.jar', 'jar');
    put(f, 'world/level.dat', 'world 0');
    final c = controller(f);
    final signals = <SessionSignal>[];
    c.signals.listen(signals.add);
    unawaited(c.start());
    await until(() => c.prompt == SessionPrompt.eula);
    expect(isEulaAccepted(f), isFalse);
    c.answerPrompt(true);
    await until(() => c.phase == SessionPhase.running);
    expect(isEulaAccepted(f), isTrue);
    expect(c.launchInfo!.javaVersion, '21.0.5');
    expect(c.launchInfo!.port, 25565);
    expect(c.addresses, ['192.0.2.10']);
    expect(c.console.where((l) => l.note == ConsoleNote.ready), hasLength(1));

    servers.single.join('bob');
    await until(() => c.players.containsKey('bob'));
    servers.single.play();
    expect(c.saveNow(), SaveRequest.started);
    await until(() => c.lastSaved != null);
    expect(signals.whereType<SignalSaved>(), isNotEmpty);

    await c.send('say ciao');
    expect(servers.single.commands, contains('say ciao'));
    expect(c.commandHistory, ['say ciao']);
    expect(c.console.last.kind, anyOf(ConsoleKind.cmd, ConsoleKind.info));

    // "stop" from the console = clean stop
    await c.send('stop');
    await c.done;
    expect(c.phase, SessionPhase.ended);
    expect(c.active, isFalse);
    final sp = (await client.space(space)).summary;
    expect(sp.lock, isNull);
    expect(sp.headN, greaterThanOrEqualTo(2));
    expect(signals.whereType<SignalEnded>().single.ok, isTrue);
  });

  test('EULA declined: no server, the lock is freed again', () async {
    final f = dir('pc');
    put(f, 'server.jar', 'jar');
    final c = controller(f);
    unawaited(c.start());
    await until(() => c.prompt != null);
    c.answerPrompt(false);
    await c.done;
    expect(c.phase, SessionPhase.failed);
    expect(c.error, isA<EulaDeclined>());
    expect(servers, isEmpty);
    expect((await client.space(space)).summary.lock, isNull);
    expect(c.lockReleased, isTrue);
  });

  test('Java missing: clear error, no server started', () async {
    final f = dir('pc');
    put(f, 'server.jar', 'jar');
    put(f, 'eula.txt', 'eula=true\n');
    final c = controller(f, e: env(javas: const []));
    await c.start();
    expect(c.phase, SessionPhase.failed);
    expect(c.error, isA<JavaMissing>());
    expect(servers, isEmpty);
  });

  test('the guard writes its log beside the ones of the app', () async {
    final f = dir('pc');
    put(f, 'server.jar', 'jar');
    put(f, 'eula.txt', 'eula=true\n');
    final asked = File(dir('asked'));
    final guard = File(dir('guard.sh'))
      ..writeAsStringSync('#!/bin/sh\nprintf "%s\\n" "\$@" > "${asked.path}"\nexit 1\n');
    Process.runSync('chmod', ['755', guard.path]);
    final c = SessionController(
      client: client,
      space: space,
      name: 'Survival',
      folder: f,
      env: SessionEnv(config: _config, findJava: env().findJava, addresses: env().addresses),
      processEnv: {'MINESYNC_GUARD': guard.path, 'MINESYNC_LOG_DIR': dir('logs')},
    );
    addTearDown(c.dispose);
    await c.start();
    final args = asked.readAsLinesSync();
    expect(args[args.indexOf('--log') + 1], '${dir('logs')}/guard.log');
  }, testOn: 'linux || mac-os');

  group('conflict with local changes', () {
    late String mine;
    late String other;

    setUp(() async {
      mine = dir('mine');
      other = dir('other');
      put(mine, 'server.jar', 'jar');
      put(mine, 'eula.txt', 'eula=true\n');
      put(mine, 'world/level.dat', 'v1');
      await pushFrom(mine); // #1
      await SyncEngine(client, space, other).pull();
      put(other, 'world/level.dat', 'v2 di bob');
      await pushFrom(other); // #2
      put(mine, 'world/level.dat', 'v1 + mie modifiche');
    });

    test('stops before the game and asks; Annulla changes nothing', () async {
      final c = controller(mine);
      await c.start();
      expect(c.phase, SessionPhase.conflict);
      expect(c.conflict!.changed, contains('world/level.dat'));
      expect(c.conflict!.base, 1);
      expect(c.conflict!.head, 2);
      await c.resolveConflict(ConflictChoice.cancel);
      await c.done;
      expect(c.phase, SessionPhase.cancelled);
      expect(File('$mine/world/level.dat').readAsStringSync(), 'v1 + mie modifiche');
      expect((await client.space(space)).summary.headN, 2);
      expect(servers, isEmpty);
    });

    test('hub version: backup of my files, then we play', () async {
      final c = controller(mine);
      await c.start();
      expect(c.phase, SessionPhase.conflict);
      unawaited(c.resolveConflict(ConflictChoice.useHub));
      await until(() => c.phase == SessionPhase.running);
      expect(File('$mine/world/level.dat').readAsStringSync(), 'v2 di bob');
      final backups = Directory('$mine/.minesync/backup').listSync(recursive: true);
      final saved = backups.whereType<File>().where((f) => f.path.endsWith('level.dat'));
      expect(saved.single.readAsStringSync(), 'v1 + mie modifiche');
      final notice = c.notices.singleWhere((n) => n.code == 'localBackup');
      expect(File('${notice.paths.single}/world/level.dat').existsSync(), isTrue);
      for (final s in [AppStrings(Lang.it), AppStrings(Lang.en)]) {
        expect(
          s.session.noticeText(notice.code, notice.paths, s.sync),
          contains(notice.paths.single),
        );
      }
      expect(await c.stopAndWait(), isTrue);
      expect(c.phase, SessionPhase.ended);
    });

    test('mine as the new version: #3 for everyone, #2 stays in the history', () async {
      final c = controller(mine);
      await c.start();
      unawaited(c.resolveConflict(ConflictChoice.keepMine));
      await until(() => c.phase == SessionPhase.running);
      expect(File('$mine/world/level.dat').readAsStringSync(), 'v1 + mie modifiche');
      final gens = await client.generations(space);
      expect(gens.map((g) => g.n), containsAll([1, 2, 3]));
      final head = await client.generation(space, n: 3);
      expect(head.manifest['world/level.dat'], isNotNull);
      expect(await c.stopAndWait(), isTrue);
      expect(c.notices.map((n) => n.code), contains('keptMine'));
    });

    test('S10 Keep mine whose upload fails: the base is untouched, the conflict stays', () async {
      // bob's #3 adds many files: uploading this folder over it would
      // remove most of them, and the hub's guard refuses the upload
      for (var i = 0; i < 30; i++) {
        put(other, 'world/region/r.$i.mca', 'bob $i');
      }
      await pushFrom(other); // #3
      final c = controller(mine);
      await c.start();
      expect(c.phase, SessionPhase.conflict);
      await c.resolveConflict(ConflictChoice.keepMine);
      expect(c.phase, SessionPhase.failed);
      expect(c.error, isA<SyncException>());
      expect((await client.space(space)).summary.headN, 3);
      // the base is still the one the files come from: the conflict is
      // asked again instead of the folder going up as plain local changes
      expect(LocalState(mine).loadBase(space)!.n, 1);
      final again = controller(mine);
      await again.start();
      expect(again.phase, SessionPhase.conflict);
      expect(again.conflict!.diverged, isTrue);
      await again.resolveConflict(ConflictChoice.cancel);
    });

    test('S7 the prefetch leaves alone the folder of the session being started', () async {
      final app = AppState(
        AppDeps(
          configDir: dir('config'),
          platform: PlatformServices.inert(),
          pollEvery: const Duration(seconds: 30),
          session: env(),
        ),
      );
      addTearDown(app.dispose);
      await app.connectTo('127.0.0.1:${hub.port}');
      await app.link(space, mine);
      final s = await app.play(space);
      await until(() => s.phase == SessionPhase.conflict);
      // while the choice waits (and later while the session syncs) a new
      // version arrives: the prefetch must not start a second engine on
      // the same folder
      final ss = app.spaceState(space);
      var background = false;
      void watch() => background |= ss.transfer?.background ?? false;
      ss.addListener(watch);
      addTearDown(() => ss.removeListener(watch));
      put(other, 'world/level.dat', 'v3 from bob');
      await pushFrom(other); // #3
      await app.refreshSpaces();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await ss.whenIdle();
      expect(background, isFalse);
      expect(File('$mine/world/level.dat').readAsStringSync(), 'v1 + mie modifiche');
      await s.resolveConflict(ConflictChoice.cancel);
    });
  });

  test('S9 a server of another session still running in the folder: nothing starts', () async {
    final f = dir('pc');
    put(f, 'server.jar', 'jar');
    put(f, 'eula.txt', 'eula=true\n');
    // a process group of its own, alive, recorded by a guard whose app
    // (here the test itself) is alive too
    final other = await Process.start('setsid', ['sleep', '300']);
    addTearDown(() => Process.killPid(other.pid, ProcessSignal.sigkill));
    await until(() => File('/proc/${other.pid}/cmdline').readAsStringSync().contains('sleep'));
    GuardPidFile(guard: other.pid, server: other.pid, app: pid).write(guardPidFile(f));
    final locksBefore = (await client.events()).where((e) => e.type == EventType.lock).length;
    final c = controller(f);
    await c.start();
    expect(c.phase, SessionPhase.failed);
    expect(c.error, isA<ServerStillRunning>());
    expect(servers, isEmpty);
    expect(c.lockReleased, isFalse, reason: 'never taken: nothing to give back');
    final locks = (await client.events()).where((e) => e.type == EventType.lock).length;
    expect(locks, locksBefore, reason: 'no lock taken');
    expect(
      AppStrings(Lang.en).sessionDialogs.serverStillRunningText,
      contains('still running in this folder'),
    );
  }, testOn: 'linux');

  test('AppState.play: session exposed, session route, closing after the end', () async {
    final f = dir('pc');
    put(f, 'server.jar', 'jar');
    put(f, 'eula.txt', 'eula=true\n');
    final app = AppState(
      AppDeps(
        configDir: dir('config'),
        platform: PlatformServices.inert(),
        pollEvery: const Duration(seconds: 5),
        session: env(),
      ),
    );
    addTearDown(app.dispose);
    await app.connectTo('127.0.0.1:${hub.port}');
    await app.link(space, f);
    await app.setPref('notify.everySave', true);
    final s = await app.play(space);
    expect(app.session, same(s));
    expect(app.route, ServerRoute(space));
    await until(() => s.phase == SessionPhase.running);
    expect(app.hosting, isTrue);
    await expectLater(app.play(space), throwsStateError);
    servers.single.play();
    s.saveNow();
    await until(() => s.lastSaved != null);
    final notes = app.deps.platform.notifications as InertNotifications;
    await until(() => notes.shown.isNotEmpty);
    expect(notes.shown.first.$1, 'Survival');
    expect(await s.stopAndWait(), isTrue);
    expect(app.hosting, isFalse);
    app.closeSession();
    expect(app.session, isNull);
  });

  test('session ended but still on screen: a friend\'s start is notified', () async {
    // a hub with two players: alice on 127.0.0.1, bob on 127.0.0.2
    final h2 = await Hub.start(
      HubConfig(
        dataDir: '${tmp.path}/data2',
        address: InternetAddress.loopbackIPv4,
        port: 0,
        devUsers: const {'127.0.0.1': 'alice', '127.0.0.2': 'bob'},
        admins: const ['dev-alice'],
        keepAlive: const Duration(milliseconds: 200),
      ),
      log: (_) {},
    );
    addTearDown(h2.close);
    final alice = HubClient(Uri.parse('http://127.0.0.1:${h2.port}/'));
    addTearDown(() => alice.close(force: true));
    final bob = HubClient(Uri.parse('http://127.0.0.2:${h2.port}/'));
    addTearDown(() => bob.close(force: true));
    final id = (await alice.createSpace('Survival', Profile.minecraft)).id;
    final f = dir('pc2');
    put(f, 'server.jar', 'jar');
    put(f, 'eula.txt', 'eula=true\n');
    final app = AppState(
      AppDeps(
        configDir: dir('config2'),
        platform: PlatformServices.inert(),
        pollEvery: const Duration(seconds: 5),
        session: env(),
      ),
    );
    addTearDown(app.dispose);
    await app.connectTo('127.0.0.1:${h2.port}');
    await app.link(id, f);
    final s = await app.play(id);
    await until(() => s.phase == SessionPhase.running);
    expect(await s.stopAndWait(), isTrue);
    // the «Ended» screen is still open: the session is not closed
    expect(app.session, same(s));
    final notes = app.deps.platform.notifications as InertNotifications;
    notes.shown.clear();
    final l = await bob.acquireLock(id, const LockInfo(action: 'play'));
    addTearDown(() => bob.releaseLock(id, l.token).catchError((_) {}));
    await until(() => notes.shown.any((n) => n.$2.contains('bob')));
  });

  test('crash dialog: errors without duplicates and the reason for incompatible mods', () {
    final t = DateTime(2026);
    ConsoleEntry c(String s) => classifyLine(ServerLine(s, at: t));
    final lines = crashLines([
      c('[11:23:20] [main/INFO]: Loading 97 mods'),
      c('[11:23:28] [main/ERROR]: Incompatible mods found!'),
      c(
        "\t - Mod 'CobbleFurnies' (cobblefurnies) 1.2.1 requires version 0.20.1 or later of mod "
        "'Fabric Loader' (fabricloader), but only the wrong version is present: 0.19.5!",
      ),
      c('[11:23:29] [main/ERROR]: Incompatible mods found!'),
      c('[11:23:29] [main/ERROR]: Incompatible mods found!'),
    ]);
    expect(lines, hasLength(2));
    expect(lines.first, startsWith("- Mod 'CobbleFurnies'"));
    expect(lines.last, contains('Incompatible mods found!'));
  });

  test('hub off at stop: the end of the session does not say «salvato sull\'hub»', () async {
    final f = dir('pc');
    put(f, 'server.jar', 'jar');
    put(f, 'eula.txt', 'eula=true\n');
    final c = controller(f);
    unawaited(c.start());
    await until(() => c.phase == SessionPhase.running);
    servers.single.play();
    // the hub goes down: the final upload cannot succeed
    await hub.close();
    await c.stop();
    await c.done.timeout(const Duration(seconds: 60));
    expect(c.phase, SessionPhase.ended);
    expect(c.finalUploadFailed, isTrue);
    expect(
      AppStrings(Lang.it).sessionDialogs.endedNotUploaded('Survival'),
      contains('resta su questo PC'),
    );
  });

  test('console lines: levels and entries', () {
    final t = DateTime(2026);
    ConsoleEntry c(String s, {bool err = false}) => classifyLine(ServerLine(s, at: t, stderr: err));
    expect(c('[18:00:00] [Server thread/WARN]: Can\'t keep up!').kind, ConsoleKind.warn);
    expect(c('[18:00:00] [Server thread/ERROR]: boom').level, 'ERR');
    expect(c('[18:00:00] [Server thread/INFO]: bob joined the game').kind, ConsoleKind.join);
    expect(c('[18:00:00] [Server thread/INFO]: <bob> bob joined the game').kind, ConsoleKind.info);
    expect(c('[18:00:00] [Server thread/INFO] [minecraft/X]: Done').text, 'Done');
    expect(c('qualcosa', err: true).kind, ConsoleKind.err);
  });

  group('session settings from the hub', () {
    /// The server's own rule (server › «Administration» › «Values for this server»).
    Future<void> override(Map<String, Object?> sessions) async {
      final h = HttpClient();
      try {
        final req = await h.openUrl(
          'PATCH',
          Uri.parse('http://127.0.0.1:${hub.port}/api/v1/spaces/$space'),
        );
        req.headers
          ..set(csrfHeader, '1')
          ..contentType = ContentType.json;
        req.write(
          jsonEncode({
            'overrides': {'sessions': sessions},
          }),
        );
        final res = await req.close();
        await res.drain<void>();
        expect(res.statusCode, 200);
      } finally {
        h.close();
      }
    }

    Future<SessionController> running({ServerPrefs prefs = const ServerPrefs()}) async {
      final f = dir('pc');
      put(f, 'server.jar', 'jar');
      put(f, 'eula.txt', 'eula=true');
      put(f, 'world/level.dat', 'world 0');
      final c = SessionController(
        client: client,
        space: space,
        name: 'Survival',
        folder: f,
        env: env(),
        prefs: prefs,
        me: 'alice',
      );
      addTearDown(c.dispose);
      unawaited(c.start());
      await until(() => c.phase == SessionPhase.running);
      return c;
    }

    test('saving, shutdown and restarts as the hub wants them for the server', () async {
      await override({
        'autosaveMinutes': 7,
        'autostop': false,
        'autostopMinutes': 3,
        'crashRestarts': 4,
      });
      final c = await running();
      expect(c.config.autosaveEvery, const Duration(minutes: 7));
      expect(c.config.emptyStopAfter, const Duration(minutes: 3));
      expect(c.config.maxRestarts, 4);
      // the internal timings remain the app's
      expect(c.config.flushWait, _config.flushWait);
      expect(c.autostop, isFalse);
      final next = c.nextSaveAt!;
      expect(next.difference(DateTime.now()).inMinutes, greaterThanOrEqualTo(6));
      // the session switch applies only to this session
      c.autostop = true;
      expect(c.autostop, isTrue);
      await c.stopAndWait();
    });

    test('the server preference on this PC wins over the hub', () async {
      await override({'autostop': false});
      final c = await running(prefs: const ServerPrefs(autostop: true));
      expect(c.autostop, isTrue);
      expect(c.config.autostop, isFalse);
      await c.stopAndWait();
    });
  });

  test('bandwidth limit from the preferences', () {
    expect(UploadLimit.fromPrefs(const {}).bytesPerSecond(null), 0);
    expect(UploadLimit.fromPrefs(const {}).bytesPerSecond(1000), 700);
    final p = {
      'uploadLimit': const UploadLimit(mode: UploadLimitMode.percent, percent: 50).toJson(),
    };
    expect(UploadLimit.fromPrefs(p).bytesPerSecond(1000), 500);
    expect(
      UploadLimit.fromPrefs({
        'uploadLimit': {'mode': 'fixed', 'kib': 64},
      }).bytesPerSecond(null),
      64 * 1024,
    );
    expect(
      UploadLimit.fromPrefs({
        'uploadLimit': {'mode': 'none'},
      }).bytesPerSecond(1000),
      0,
    );
  });
}
