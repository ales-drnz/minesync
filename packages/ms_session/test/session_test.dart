// Session tests with a fake hub and server. The names cite the rules in
// docs/spec/behaviour.md.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:logging/logging.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_core/testing/fake_hub.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_session/ms_session.dart';
import 'package:ms_session/testing/fake_server.dart';
import 'package:test/test.dart';

void main() {
  late FakeHub hub;
  late HubClient client;
  late HashPool pool;
  late Directory tmp;
  late String space;
  late List<FakeServer> servers;

  setUpAll(() => pool = HashPool.spawn(2));
  tearDownAll(() => pool.close());
  setUp(() async {
    hub = await FakeHub.start()
      ..heartbeatMs = 50;
    client = HubClient(hub.uri, idleTimeout: const Duration(seconds: 5));
    tmp = Directory.systemTemp.createTempSync('ms_session');
    space = hub.createSpace('Survival');
    servers = [];
  });
  tearDown(() async {
    client.close(force: true);
    await hub.close();
    tmp.deleteSync(recursive: true);
  });

  String root() => '${tmp.path}/world';

  SyncEngine engine({int uploadLimit = 0}) => SyncEngine(
    client,
    space,
    root(),
    pool: pool,
    retryDelay: const Duration(milliseconds: 10),
    uploadLimit: uploadLimit,
  );

  Session session({
    SessionConfig config = const SessionConfig(
      autosaveEvery: Duration(milliseconds: 300),
      emptyStopAfter: null,
      maxRestarts: 0,
      flushWait: Duration(milliseconds: 500),
      quietStable: Duration(milliseconds: 100),
      quietCap: Duration(seconds: 2),
    ),
    int uploadLimit = 0,
    void Function(FakeServer)? setup,
    bool followHub = false,
  }) => Session(
    engine: engine(uploadLimit: uploadLimit),
    parse: minecraftParse,
    config: config,
    followHub: followHub,
    port: 25565,
    launch: () async {
      final s = FakeServer(root());
      setup?.call(s);
      servers.add(s);
      s.boot();
      return s;
    },
  );

  Future<T> until<T>(Stream<SessionEvent> events, bool Function(SessionEvent) test) async =>
      await events.firstWhere(test).timeout(const Duration(seconds: 10)) as T;

  String hubFile(String rel) => utf8.decode(hub.blobs[hub.head(space)!.manifest[rel]!.h]!);

  /// [size] random bytes in [rel]: they do not compress in transit.
  void noise(String rel, int size) {
    final rng = Random(size);
    File('${root()}/$rel')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.generate(size, (_) => rng.nextInt(256)));
  }

  void putLocal(String rel, String content) => File('${root()}/$rel')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  test('full session: start, automatic save, stop and final upload', () async {
    final s = session();
    final events = <SessionEvent>[];
    s.events.listen(events.add);
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single.play();
    final saved = await until<SavedToHub>(s.events, (e) => e is SavedToHub);
    expect(saved.generation, greaterThanOrEqualTo(1));
    expect(hubFile('world/level.dat'), 'world 1');
    expect(s.lockReleased, isFalse);
    await s.stop();
    await run;
    expect(s.state, SessionState.ended);
    expect(s.lockReleased, isTrue);
    expect(hubFile('world/level.dat'), 'world 1 saved at stop');
    // B-SESSION-04: every save-off has its save-on
    final c = servers.single.commands;
    expect(c.where((x) => x == 'save-off').length, c.where((x) => x == 'save-on').length);
    expect(hub.head(space)!.summary.kind, GenerationKind.push);
    expect(events.whereType<SessionWarning>(), isEmpty);
  });

  test('B-SESSION-30 hub unreachable during a save: retry as soon as it is back', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 0,
        flushWait: Duration(milliseconds: 500),
        quietStable: Duration(milliseconds: 100),
        quietCap: Duration(seconds: 2),
        uploadRetry: Duration(milliseconds: 200),
      ),
    );
    final events = <SessionEvent>[];
    s.events.listen(events.add);
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    final before = hub.head(space)?.n ?? 0;
    servers.single.play();
    hub.down = true;
    expect(s.saveNow(), SaveRequest.started);
    // the hub is tried before touching the server: the save already fails
    final failed = await until<SessionWarning>(
      s.events,
      (e) => e is SessionWarning && (e.code == 'saveFailed' || e.code == 'uploadFailed'),
    );
    expect(failed.cause, anyOf(isA<HubUnreachable>(), isA<TransferStalled>()));
    // while the hub is down only it is probed: no save-off on the server
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(servers.single.commands, isNot(contains('save-off')));
    expect(servers.single.commands, isNot(contains('save-all flush')));
    expect(hub.head(space)?.n ?? 0, before);
    // the hub is back: the save arrives without waiting for the automatic one
    hub.down = false;
    final saved = await until<SavedToHub>(s.events, (e) => e is SavedToHub);
    expect(saved.generation, before + 1);
    expect(hubFile('world/level.dat'), 'world 1');
    await s.stop();
    await run;
  });

  test(
    'B-SESSION-04 hub unreachable: the server does not stay in save-off during the retries',
    () async {
      final s = session(
        config: const SessionConfig(
          autosaveEvery: Duration(hours: 1),
          emptyStopAfter: null,
          maxRestarts: 0,
          quietStable: Duration(milliseconds: 100),
          uploadRetry: Duration(hours: 1),
        ),
      );
      final run = s.run();
      await until<StateChanged>(
        s.events,
        (e) => e is StateChanged && e.state == SessionState.running,
      );
      servers.single.play();
      hub.down = true;
      expect(s.saveNow(), SaveRequest.started);
      final w = await until<SessionWarning>(s.events, (e) => e is SessionWarning);
      expect(w.code, 'saveFailed');
      // neither save-off nor flush: the world keeps saving on its own
      expect(servers.single.commands, isEmpty);
      expect(servers.single.saveOn, isTrue);
      hub.down = false;
      await s.stop();
      await run;
    },
  );

  test('S2 stop during a save: a single upload, the final one', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 0,
        // the wait for still files keeps the cycle open while the stop arrives
        quietStable: Duration(milliseconds: 400),
        uploadRetry: Duration(hours: 1),
      ),
    );
    final warnings = <String>[];
    s.events.listen((e) {
      if (e is SessionWarning) warnings.add(e.code);
    });
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single.play();
    final before = hub.head(space)?.n ?? 0;
    putLocal('giocato.txt', '1');
    expect(s.saveNow(), SaveRequest.started);
    // inside the wait for still files (400 ms): the snapshot is not made yet
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(s.state, SessionState.saving);
    await s.stop();
    await run;
    expect(hub.head(space)!.n, before + 1);
    expect(hub.head(space)!.summary.kind, isNot(GenerationKind.autosave));
    expect(hubFile('giocato.txt'), '1');
    expect(warnings, isNot(contains('finalPushFailed')));
    expect(hub.lockOwnerOf(space), isNull);
  });

  // Both ends of a server that arrive while a save cycle is open. The hub holds
  // the pushes: with the first one still open the cycle has all the time to
  // start a second one on the same base, which is the race.
  for (final (name, crash) in [('stop', false), ('crash', true)]) {
    test('S2 $name during a save: never two pushes at once', () async {
      final s = session(
        config: const SessionConfig(
          autosaveEvery: Duration(hours: 1),
          emptyStopAfter: null,
          maxRestarts: 0,
          quietStable: Duration(milliseconds: 100),
          uploadRetry: Duration(hours: 1),
        ),
      );
      final events = <SessionEvent>[];
      s.events.listen(events.add);
      final run = s.run();
      await until<StateChanged>(
        s.events,
        (e) => e is StateChanged && e.state == SessionState.running,
      );
      servers.single.play();
      expect(s.saveNow(), SaveRequest.started);
      while (!servers.single.commands.contains('save-all flush')) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      // confirmed, now waiting for still files
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final hold = hub.holdPushes = Completer<void>();
      if (crash) {
        servers.single.crash();
      } else {
        unawaited(s.stop());
      }
      int pushes() => hub.calls['POST spaces/pushes'] ?? 0;
      while (pushes() == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      // longer than what is left of the cycle
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(pushes(), 1);
      hold.complete();
      hub.holdPushes = null;
      await run;
      expect(events.whereType<SessionWarning>(), isEmpty);
      expect(hub.head(space)!.n, 1);
      expect(
        hub.head(space)!.summary.message,
        crash ? AutoMessage.afterCrash : AutoMessage.sessionEnd,
      );
      expect(hubFile('world/level.dat'), crash ? 'world 1' : 'world 1 saved at stop');
    });
  }

  test('S2 crash during a save: its copy is not taken under the restarted server', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 1,
        // the wait for still files is the part of the cycle left at the crash
        quietStable: Duration(milliseconds: 400),
        uploadRetry: Duration(hours: 1),
      ),
    );
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single.play();
    expect(s.saveNow(), SaveRequest.started);
    while (!servers.single.commands.contains('save-all flush')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    servers.single.crash();
    while (servers.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    // the new server has saving on: it writes when it wants
    servers.last.write('world/level.dat', 'half written');
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(hub.head(space)!.n, 1);
    expect(hubFile('world/level.dat'), 'world 1');
    await s.stop();
    await run;
  });

  test(
    'S4 hub unreachable at close: the world uploads as soon as it is back, then the lock',
    () async {
      final s = session(
        config: const SessionConfig(
          autosaveEvery: Duration(hours: 1),
          emptyStopAfter: null,
          maxRestarts: 0,
          quietStable: Duration(milliseconds: 100),
          uploadRetry: Duration(milliseconds: 200),
        ),
      );
      final run = s.run();
      await until<StateChanged>(
        s.events,
        (e) => e is StateChanged && e.state == SessionState.running,
      );
      putLocal('giocato.txt', '1');
      hub.down = true;
      final before = hub.head(space)?.n ?? 0;
      await s.stop();
      // the final upload waits for the hub while holding the lock
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(hub.lockOwnerOf(space), isNotNull);
      hub.down = false;
      await run.timeout(const Duration(seconds: 10));
      expect(hub.head(space)!.n, greaterThan(before));
      expect(hubFile('giocato.txt'), '1');
      expect(hub.lockOwnerOf(space), isNull);
    },
  );

  test('S4 stop during a save: the half-written world never reaches the hub', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 0,
        quietStable: Duration(milliseconds: 150),
      ),
      setup: (f) => f
        ..write('world/region/last.mca', 'old')
        ..stopDelay = const Duration(seconds: 1)
        ..lastWrite = ('world/region/last.mca', 'new'),
    );
    final events = <SessionEvent>[];
    s.events.listen(events.add);
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    s.saveNow();
    while (!servers.single.commands.contains('save-all flush')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    await Future<void>.delayed(const Duration(milliseconds: 30));
    unawaited(s.stop());
    await run;
    expect(events.whereType<SavedToHub>(), hasLength(1));
    expect(hub.head(space)!.n, 1);
    expect(hubFile('world/level.dat'), contains('saved at stop'));
    expect(hubFile('world/region/last.mca'), 'new');
  });

  test('S4 final upload failed: the lock is not released', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 0,
        quietStable: Duration(milliseconds: 100),
        uploadRetry: Duration(milliseconds: 200),
      ),
    );
    final warnings = <String>[];
    s.events.listen((e) {
      if (e is SessionWarning) warnings.add(e.code);
    });
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    putLocal('giocato.txt', '1');
    hub.failCommits = true;
    await s.stop();
    await run;
    expect(warnings, contains('finalPushFailed'));
    expect(hub.lockOwnerOf(space), isNotNull);
  });

  /// A whole session whose release of the lock meets [before]; the log of the
  /// session, complete once the lock is settled.
  Future<List<String>> releasing(
    void Function() before, {
    void Function()? settled,
    required bool released,
  }) async {
    final log = <String>[];
    final sub = Logger('session').onRecord.listen((r) => log.add('${r.level.name} ${r.message}'));
    addTearDown(sub.cancel);
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 0,
        uploadRetry: Duration(milliseconds: 100),
      ),
    );
    s.events.listen((e) {
      if (e is SavedToHub) before();
    });
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single.play();
    await s.stop();
    await run;
    expect(s.state, SessionState.ended);
    expect(log, hasLength(1));
    if (settled != null) {
      expect(s.lockReleased, isFalse);
      settled();
      while (log.length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
    expect(s.lockReleased, released);
    return log;
  }

  test('the log tells a lock that stays: hub down, then back', () async {
    final log = await releasing(
      () => hub.down = true,
      settled: () => hub.down = false,
      released: true,
    );
    expect(log, [
      'WARNING lock of survival not released: trying again until it expires',
      'INFO lock of survival released',
    ]);
    expect(hub.lockOwnerOf(space), isNull);
  });

  test('the log tells a lock that stays: hub down to the end', () async {
    hub.lockTtl = const Duration(milliseconds: 600);
    final log = await releasing(() => hub.down = true, settled: () {}, released: false);
    expect(log.last, 'WARNING lock of survival never released: it has expired by now');
  });

  test('the log tells a lock that stays: refused by the hub', () async {
    final log = await releasing(
      () =>
          hub.stubs['DELETE spaces/survival/lock'] = (_, _) =>
              throw const ApiError(ErrorCode.internal, 'boom'),
      released: false,
    );
    expect(log, ['WARNING lock of survival not released: it expires by itself']);
  });

  test('S5 an outbox file that cannot be deleted does not skip the final upload', () async {
    final s = session();
    final events = <SessionEvent>[];
    s.events.listen(events.add);
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single.play();
    await until<SavedToHub>(s.events, (e) => e is SavedToHub);
    // a file the final upload cannot remove from the outbox, as on Windows
    // when Defender holds one of its blobs: a read-only folder makes the
    // deletion fail here too
    final stuck = Directory('${root()}/.minesync/outbox/stuck')..createSync(recursive: true);
    File('${stuck.path}/held').writeAsStringSync('x');
    Process.runSync('chmod', ['555', stuck.path]);
    addTearDown(() => Process.runSync('chmod', ['755', stuck.path]));
    await s.stop();
    await run;
    expect(s.state, SessionState.ended);
    expect(hubFile('world/level.dat'), 'world 1 saved at stop');
    expect(
      events.whereType<SessionWarning>().map((w) => w.code),
      isNot(contains('finalPushFailed')),
    );
  }, testOn: '!windows');

  test('B-SESSION-10 the lock says "play", with port and players', () async {
    final s = session();
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single.join('alice');
    await until<PlayersChanged>(s.events, (e) => e is PlayersChanged);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final info = hub.lockInfos[space]!;
    expect(info['action'], 'play');
    expect(info['port'], 25565);
    expect(info['players'], ['alice']);
    // listening: the hub can probe the port (while starting it could not)
    expect(info['ready'], true);
    await s.stop();
    await run;
  });

  test('B-SESSION-04 slow uplink: save-on right away, no new save-off during the upload', () async {
    final s = session(uploadLimit: 100 * 1024); // 100 KiB/s
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    // random data: compressed it would not become a slow upload
    final srv = servers.single;
    noise('world/big.dat', 300 * 1024);
    final sw = Stopwatch()..start();
    // the save-on arrives before the upload (~3 s) has finished
    while (!srv.commands.contains('save-on')) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
    await until<SavedToHub>(s.events, (e) => e is SavedToHub);
    // during the upload the ticks were skipped: a single save-off so far
    expect(srv.commands.where((c) => c == 'save-off').length, 1);
    await s.stop();
    await run;
  });

  test('B-SESSION-05 manual save during the upload: queued; stop cancels the upload', () async {
    final s = session(
      uploadLimit: 50 * 1024,
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 0,
        quietStable: Duration(milliseconds: 100),
      ),
    );
    final saved = <SavedToHub>[];
    s.events.listen((e) {
      if (e is SavedToHub) saved.add(e);
    });
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    // just under 2 MiB (a single blob) at 50 KiB/s: ~40 s
    noise('world/big.dat', (2 << 20) - 1);
    expect(s.saveNow(), SaveRequest.started);
    while (servers.single.commands.where((c) => c == 'save-on').isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(s.saveNow(), SaveRequest.queued);
    final sw = Stopwatch()..start();
    await s.stop();
    await run;
    expect(sw.elapsed, lessThan(const Duration(seconds: 15)));
    // the cancelled autosave is not reported; the final upload is
    expect(saved, hasLength(1));
    expect(
      hub.blobs[hub.head(space)!.manifest['world/big.dat']!.h],
      File('${root()}/world/big.dat').readAsBytesSync(),
    );
  });

  test('B-SESSION-06 crash during the game: state uploaded, session in error', () async {
    final s = session();
    final crashes = <ServerCrashed>[];
    s.events.listen((e) {
      if (e is ServerCrashed) crashes.add(e);
    });
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single
      ..play()
      ..crash();
    await run;
    expect(s.state, SessionState.failed);
    expect(crashes.single.restarting, isFalse);
    expect(hubFile('world/level.dat'), 'world 1');
  });

  test('G-16 after a crash the server restarts (at most N times)', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 2,
        quietStable: Duration(milliseconds: 100),
      ),
    );
    final run = s.run();
    for (var i = 0; i < 3; i++) {
      await until<StateChanged>(
        s.events,
        (e) => e is StateChanged && e.state == SessionState.running,
      );
      servers.last.crash();
    }
    await run;
    expect(servers, hasLength(3));
    expect(s.state, SessionState.failed);
  });

  /// A crash whose upload the hub refuses, then a start that fails; [before]
  /// runs at that start. The lock as the others see it, and the warnings.
  Future<List<String>> crashThenNoRestart({void Function()? before}) async {
    final s = Session(
      engine: engine(),
      parse: minecraftParse,
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 2,
        uploadRetry: Duration(milliseconds: 100),
      ),
      launch: () async {
        if (servers.isNotEmpty) {
          before?.call();
          throw StateError('no Java any more');
        }
        final f = FakeServer(root());
        servers.add(f);
        f.boot();
        return f;
      },
    );
    final warnings = <String>[];
    s.events.listen((e) {
      if (e is SessionWarning) warnings.add(e.code);
    });
    final failed = expectLater(s.run(), throwsStateError);
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    hub.failCommits = true;
    servers.single
      ..play()
      ..crash();
    await failed;
    expect(s.state, SessionState.failed);
    return warnings;
  }

  test('crash not uploaded and restart failed: the lock stays, the next session uploads', () async {
    final warnings = await crashThenNoRestart();
    expect(warnings, ['pushAfterCrashFailed', 'finalPushFailed']);
    // the newest world is only here: nobody may start from the old one
    expect(hub.lockOwnerOf(space), isNotNull);
    hub.failCommits = false;
    final next = session();
    final run = next.run();
    await until<StateChanged>(
      next.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    expect(hubFile('world/level.dat'), 'world 1');
    await next.stop();
    await run;
    expect(hub.lockOwnerOf(space), isNull);
  });

  test('crash not uploaded and restart failed: uploaded at the end if the hub takes it', () async {
    final warnings = await crashThenNoRestart(before: () => hub.failCommits = false);
    expect(warnings, ['pushAfterCrashFailed']);
    expect(hubFile('world/level.dat'), 'world 1');
    expect(hub.lockOwnerOf(space), isNull);
  });

  test('stop requested after a crash, before the restart: the server does not restart', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 2,
        quietStable: Duration(milliseconds: 100),
      ),
    );
    // «Don't restart» in the crash dialog: the server is already dead
    s.events.listen((e) {
      if (e is ServerCrashed) unawaited(s.stop());
    });
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single
      ..play()
      ..crash();
    await run.timeout(const Duration(seconds: 10));
    expect(servers, hasLength(1));
    expect(s.state, SessionState.ended);
  });

  test('stop requested while the server starts: it reaches the freshly started server', () async {
    late Session s;
    s = Session(
      engine: engine(),
      parse: minecraftParse,
      config: const SessionConfig(autosaveEvery: Duration(hours: 1), emptyStopAfter: null),
      port: 25565,
      launch: () async {
        final f = FakeServer(root());
        servers.add(f);
        unawaited(s.stop());
        await Future<void>.delayed(const Duration(milliseconds: 50));
        f.boot();
        return f;
      },
    );
    await s.run().timeout(const Duration(seconds: 10));
    expect(servers.single.running, isFalse);
    expect(s.state, SessionState.ended);
  });

  test('B-SESSION-07 a write 400 ms after the confirmation enters the snapshot', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 0,
        quietStable: Duration(milliseconds: 700),
      ),
      setup: (srv) => srv.lateWrite = (
        const Duration(milliseconds: 400),
        'world/data/mod.dat',
        'scritto tardi',
      ),
    );
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    s.saveNow();
    await until<SavedToHub>(s.events, (e) => e is SavedToHub);
    expect(hubFile('world/data/mod.dat'), 'scritto tardi');
    await s.stop();
    await run;
  });

  test('G-18 unconfirmed save: no snapshot, save-on anyway', () async {
    final s = session(setup: (srv) => srv.confirmSaves = false);
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single.play();
    final w = await until<SessionWarning>(s.events, (e) => e is SessionWarning);
    expect(w.code, 'saveNotConfirmed');
    expect(servers.single.commands, contains('save-on'));
    expect(hub.head(space), isNull);
    await s.stop();
    await run;
    expect(hubFile('world/level.dat'), 'world 1 saved at stop');
  });

  test('B-SESSION-08 space deleted: clean stop, only once', () async {
    final s = session();
    final alerts = <SessionAlert>[];
    s.events.listen((e) {
      if (e is SessionAlert) alerts.add(e);
    });
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    hub.deleteSpace(space);
    await run;
    expect(alerts.map((a) => a.kind), ['spaceGone']);
    expect(servers.single.stops, 1);
  });

  test('B-SESSION-03 lock stolen: alarm and stop, no final upload', () async {
    final s = session(
      config: const SessionConfig(autosaveEvery: Duration(hours: 1), emptyStopAfter: null),
    );
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single.play();
    hub.stealLock(space, 'bob');
    await run;
    expect(s.state, SessionState.ended);
    expect(hub.head(space), isNull);
    // the world stays here, intact
    expect(File('${root()}/world/level.dat').readAsStringSync(), 'world 1 saved at stop');
  });

  test('G-17 empty server: automatic shutdown and upload', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: Duration(milliseconds: 400),
      ),
    );
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single.join('alice');
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(s.state, SessionState.running); // someone is there
    servers.single.leave('alice');
    await run.timeout(const Duration(seconds: 5));
    expect(hub.head(space)!.n, 1);
  });

  test('G-17 time ran out during a save: shutdown as soon as it ends', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: Duration(milliseconds: 300),
        maxRestarts: 0,
        flushWait: Duration(seconds: 3),
        quietStable: Duration(milliseconds: 100),
      ),
      setup: (srv) => srv.saveDelay = const Duration(milliseconds: 800),
    );
    final warnings = <String>[];
    s.events.listen((e) {
      if (e is SessionWarning) warnings.add(e.code);
    });
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    // the save lasts longer than the time left: the tick falls in saving
    expect(s.saveNow(), SaveRequest.started);
    await run.timeout(const Duration(seconds: 5));
    expect(warnings, contains('autostop'));
    expect(s.state, SessionState.ended);
  });

  test(
    'G-17 shutdown re-enabled after the deadline: counts from then and stops the server',
    () async {
      final s = session(
        config: const SessionConfig(
          autosaveEvery: Duration(hours: 1),
          emptyStopAfter: Duration(milliseconds: 300),
          maxRestarts: 0,
          quietStable: Duration(milliseconds: 100),
        ),
      );
      final run = s.run();
      await until<StateChanged>(
        s.events,
        (e) => e is StateChanged && e.state == SessionState.running,
      );
      s.autostop = false;
      servers.single
        ..join('alice')
        ..leave('alice');
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(s.state, SessionState.running);
      final sw = Stopwatch()..start();
      s.autostop = true;
      await run.timeout(const Duration(seconds: 5));
      // not abruptly: the count restarts when it is switched back on
      expect(sw.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 250)));
      expect(s.state, SessionState.ended);
    },
  );

  test('B-SESSION-20 "stop" from the console = clean shutdown of the session', () async {
    final s = session();
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    await s.send('stop');
    await run;
    expect(servers.single.stops, 1);
    expect(s.state, SessionState.ended);
  });

  test('/stop given in game: intended shutdown, final upload, no crash', () async {
    final s = session();
    final crashes = <ServerCrashed>[];
    s.events.listen((e) {
      if (e is ServerCrashed) crashes.add(e);
    });
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single.play();
    await servers.single.stop(); // as if the server itself had asked for it
    await run;
    expect(crashes, isEmpty);
    expect(s.state, SessionState.ended);
    expect(hubFile('world/level.dat'), 'world 1 saved at stop');
  });

  test('/stop in game with a process that does not exit by itself: the session stops it', () async {
    // like cmd.exe stuck on the pause of run.bat: the server says it is
    // stopping, but the process stays alive until the console is closed
    final s = session();
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single.say('[Server thread/INFO]: Stopping server');
    await run.timeout(const Duration(seconds: 5));
    expect(servers.single.stops, 1);
    expect(s.state, SessionState.ended);
  });

  test('S11 save-on that fails for a moment is retried: the world is saved again', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 0,
        quietStable: Duration(milliseconds: 100),
        saveOnRetry: [Duration(milliseconds: 50), Duration(milliseconds: 100)],
      ),
      setup: (srv) => srv.failNext['save-on'] = 2,
    );
    final events = <SessionEvent>[];
    s.events.listen(events.add);
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    servers.single.play();
    expect(s.saveNow(), SaveRequest.started);
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    // without a save-on the server would stay in save-off until the next
    // autosave (an hour here), writing nothing to disk
    expect(servers.single.saveOn, isTrue);
    expect(events.whereType<SessionWarning>().map((w) => w.code), isNot(contains('saveOnFailed')));
    await s.stop();
    await run;
  });

  test('S11 save-on that keeps failing: warned once the retries are over', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 0,
        quietStable: Duration(milliseconds: 100),
        saveOnRetry: [Duration(milliseconds: 50)],
      ),
      setup: (srv) => srv.failNext['save-on'] = 5,
    );
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    expect(s.saveNow(), SaveRequest.started);
    final w = await until<SessionWarning>(s.events, (e) => e is SessionWarning);
    expect(w.code, 'saveOnFailed');
    expect(servers.single.failNext['save-on'], 3, reason: 'two tries');
    await s.stop();
    await run;
  });

  test('flush confirmation after a failed send: stop still works', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 0,
        quietStable: Duration(milliseconds: 100),
      ),
      setup: (srv) => srv.failSends.add('save-all flush'),
    );
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    expect(s.saveNow(), SaveRequest.started);
    final w = await until<SessionWarning>(s.events, (e) => e is SessionWarning);
    expect(w.code, 'saveFailed');
    // the command had arrived anyway: the confirmation comes late
    servers.single.say('[Server thread/INFO]: Saved the game');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await s.stop();
    await run;
    expect(servers.single.stops, 1);
    expect(s.state, SessionState.ended);
  });

  test('B-SESSION-01 non-diverging local changes uploaded before the pull', () async {
    putLocal('a.txt', '1');
    final lock = await client.acquireLock(space, const LockInfo());
    await engine().push(lock: lock);
    await client.releaseLock(space, lock.token);
    putLocal('a.txt', 'non caricato');
    final s = session();
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    expect(hub.head(space)!.n, 2);
    expect(hubFile('a.txt'), 'non caricato');
    await s.stop();
    await run;
  });

  test(
    'B-SESSION-02 diverging changes: the session does not start; with discard it does',
    () async {
      putLocal('a.txt', '1');
      final lock = await client.acquireLock(space, const LockInfo());
      await engine().push(lock: lock);
      await client.releaseLock(space, lock.token);
      hub.commitDirect(space, {'a.txt': utf8.encode('di bob')});
      putLocal('a.txt', 'mio');
      final locksBefore = hub.calls['POST spaces/lock'] ?? 0;
      await expectLater(
        session().run(),
        throwsA(isA<SyncException>().having((e) => e.kind, 'kind', SyncErrorKind.dirtyLocal)),
      );
      expect(hub.head(space)!.n, 2);
      // discovered before taking the lock: no game for the hub
      expect(hub.calls['POST spaces/lock'] ?? 0, locksBefore);
      expect(File('${root()}/a.txt').readAsStringSync(), 'mio');
      final s = session();
      final run = s.run(discardLocal: true);
      await until<StateChanged>(
        s.events,
        (e) => e is StateChanged && e.state == SessionState.running,
      );
      expect(File('${root()}/a.txt').readAsStringSync(), 'di bob');
      // who plays can be told where the replaced files are
      expect(File('${s.backup}/a.txt').readAsStringSync(), 'mio');
      await s.stop();
      await run;
    },
  );

  test('B-SESSION-02 pending snapshot and hub moved on: no lock', () async {
    putLocal('a.txt', '1');
    final lock = await client.acquireLock(space, const LockInfo());
    await engine().push(lock: lock);
    await client.releaseLock(space, lock.token);
    // autosave left in the outbox (app killed before the upload)
    putLocal('a.txt', 'mio');
    expect(await engine().snapshot(), isNotNull);
    hub.commitDirect(space, {'a.txt': utf8.encode('di bob')});
    final locksBefore = hub.calls['POST spaces/lock'] ?? 0;
    await expectLater(
      session().run(),
      throwsA(
        isA<SyncException>()
            .having((e) => e.kind, 'kind', SyncErrorKind.dirtyLocal)
            .having((e) => e.diverged, 'diverged', isTrue),
      ),
    );
    expect(hub.calls['POST spaces/lock'] ?? 0, locksBefore);
    expect(hub.head(space)!.n, 2);
    expect(File('${root()}/a.txt').readAsStringSync(), 'mio');
  });

  test('B-SESSION-15 a save confirmation counts only for the pending flush, once', () async {
    final s = session(
      config: const SessionConfig(
        autosaveEvery: Duration(hours: 1),
        emptyStopAfter: null,
        maxRestarts: 0,
        flushWait: Duration(milliseconds: 300),
        quietStable: Duration(milliseconds: 100),
      ),
    );
    final run = s.run();
    await until<StateChanged>(
      s.events,
      (e) => e is StateChanged && e.state == SessionState.running,
    );
    final server = servers.single;
    Future<SessionEvent> outcome() async {
      final e = await until<SessionEvent>(s.events, (e) => e is SavedToHub || e is SessionWarning);
      // the cycle closes (save-on) right after its event
      await Future<void>.delayed(const Duration(milliseconds: 100));
      return e;
    }

    Matcher notConfirmed() =>
        isA<SessionWarning>().having((w) => w.code, 'code', 'saveNotConfirmed');

    // nobody asked: an operator's /save-all is not ours
    server
      ..play()
      ..say('[Server thread/INFO]: Saved the game');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(s.state, SessionState.running);
    expect(hub.head(space), isNull);
    // and that confirmation does not stand for the next flush
    server.confirmSaves = false;
    expect(s.saveNow(), SaveRequest.started);
    expect(await outcome(), notConfirmed());
    expect(hub.head(space), isNull);

    server.confirmSaves = true;
    expect(s.saveNow(), SaveRequest.started);
    expect(await outcome(), isA<SavedToHub>());
    // used up: the following flush needs its own
    server
      ..play()
      ..confirmSaves = false;
    expect(s.saveNow(), SaveRequest.started);
    expect(await outcome(), notConfirmed());

    await s.stop();
    await run;
  });

  test('B-SESSION-17 facts count even if nobody follows the session, chat never', () async {
    // no listener on s.events, and the noise of a modpack start around "Done"
    final s = session(
      setup: (server) {
        for (var i = 0; i < 5000; i++) {
          server.say('[Server thread/INFO]: Loading mod $i');
        }
      },
    );
    Future<void> eventually(bool Function() test) async {
      final end = DateTime.now().add(const Duration(seconds: 10));
      while (!test()) {
        if (DateTime.now().isAfter(end)) fail('timed out in state ${s.state}');
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    final run = s.run();
    await eventually(() => s.state == SessionState.running);
    servers.single
      ..join('alice')
      ..say('[Server thread/INFO]: <alice> bob joined the game')
      ..say('[Server thread/INFO]: <alice> Stopping server')
      ..play();
    await eventually(() => s.players.isNotEmpty);
    expect(s.players, {'alice'});
    await eventually(() => hub.head(space) != null);
    expect(hubFile('world/level.dat'), 'world 1');
    expect(s.state, isNot(SessionState.stopping));
    // the lines kept for whoever opens the console later stay bounded
    expect(s.console, hasLength(s.config.consoleLines));
    await s.stop();
    await run;
    expect(s.state, SessionState.ended);
  });

  test('the real parser recognises the fake server lines and ignores chat', () {
    expect(minecraftParse('[12:00:00] [Server thread/INFO]: Saved the game'), isA<FactSaved>());
    expect(minecraftParse('[12:00:00] [Server thread/INFO]: <bob> Saved the game'), isNull);
    expect(
      minecraftParse('[12:00:00] [Server thread/INFO]: alice joined the game'),
      isA<FactJoined>(),
    );
    for (final l in [
      '[Server thread/INFO]: Done (1.0s)!',
      '[Server thread/INFO]: Saved the game',
    ]) {
      expect(minecraftParse('[12:00:00] $l'), isNotNull, reason: l);
    }
  });

  test('someone else\'s lock: the session does not start', () async {
    hub.stealLock(space, 'bob');
    await expectLater(session().run(), throwsA(isA<ApiError>()));
  });

  group('session settings from the hub', () {
    const hubSessions = SessionSettings(
      autosaveMinutes: 7,
      autostop: false,
      autostopMinutes: 3,
      crashRestarts: 4,
    );

    Future<void> runUntilPlaying(Session s) async {
      await until<StateChanged>(
        s.events,
        (e) => e is StateChanged && e.state == SessionState.running,
      );
    }

    test('with followHub the space\'s effective ones apply', () async {
      hub.setSettings(space, const SpaceSettings(sessions: hubSessions));
      final s = session(followHub: true);
      final applied = s.events.firstWhere((e) => e is SettingsApplied);
      final run = s.run();
      await runUntilPlaying(s);
      expect(((await applied) as SettingsApplied).config.autosaveEvery.inMinutes, 7);
      expect(s.config.autosaveEvery, const Duration(minutes: 7));
      expect(s.config.emptyStopAfter, const Duration(minutes: 3));
      expect(s.config.maxRestarts, 4);
      // the internal timings stay those of the session
      expect(s.config.flushWait, const Duration(milliseconds: 500));
      expect(s.autostop, isFalse);
      expect(s.nextAutosave!.difference(DateTime.now()).inMinutes, greaterThanOrEqualTo(6));
      // the local choice wins over the hub for this session
      s.autostop = true;
      expect(s.autostop, isTrue);
      await s.stop();
      await run;
      expect(s.nextAutosave, isNull);
    });

    test('without followHub (or with a hub that does not send them) the given ones stay', () async {
      hub.setSettings(space, const SpaceSettings(sessions: hubSessions));
      final s = session();
      final run = s.run();
      await runUntilPlaying(s);
      expect(s.config.autosaveEvery, const Duration(milliseconds: 300));
      expect(s.autostop, isTrue);
      await s.stop();
      await run;

      hub.setSettings(space, null);
      final t = session(followHub: true);
      final run2 = t.run();
      await runUntilPlaying(t);
      expect(t.config.autosaveEvery, const Duration(milliseconds: 300));
      await t.stop();
      await run2;
    });

    test('re-read after every automatic save', () async {
      // short period at first, then the admin changes the shutdown
      final s = session(followHub: true);
      final run = s.run();
      await runUntilPlaying(s);
      servers.single.play();
      hub.setSettings(
        space,
        const SpaceSettings(sessions: SessionSettings(autosaveMinutes: 9, crashRestarts: 1)),
      );
      final applied = await until<SettingsApplied>(s.events, (e) => e is SettingsApplied);
      expect(applied.config.autosaveEvery, const Duration(minutes: 9));
      expect(s.config.maxRestarts, 1);
      await s.stop();
      await run;
    });
  });
}
