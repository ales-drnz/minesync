// Scenarios with real processes: GuardClient → guard (compiled) → start
// script → fake server (→ grandchild). Each scenario checks that in the end
// no process with its state folder in the command line is left.
@Tags(['scenario'])
library;

import 'dart:async';
import 'dart:io';

import 'package:minesync_guard/minesync_guard.dart';
import 'package:minesync_guard/src/lines.dart';
import 'package:ms_log/ms_log.dart' show readRecent;
import 'package:test/test.dart';

import 'support/harness.dart';

late Binaries bin;
late Directory work;

void main() {
  setUpAll(() async {
    bin = await Binaries.build();
    work = Directory.systemTemp.createTempSync('ms_guard_work');
  });

  tearDownAll(() {
    bin.dispose();
    try {
      work.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows: files still open for a moment
    }
  });

  Scenario scenario(String name) {
    final s = Scenario(work, name);
    addTearDown(s.cleanup);
    return s;
  }

  /// Starts the fake server under the guard; stderr lines arrive in the log
  /// with the prefix "ERR:".
  Future<(GuardClient, LineLog)> startServer(
    Scenario s, {
    List<String> serverArgs = const [],
    bool script = false,
    bool pause = false,
    Duration grace = const Duration(seconds: 60),
    Duration graceMax = const Duration(minutes: 10),
  }) async {
    final args = ['--state', s.path, '--stop-ms', '400', ...serverArgs];
    final (exe, a) = script || pause ? bin.viaScript(args, pause: pause) : (bin.fakeServer, args);
    final c = await GuardClient.start(
      guard: [bin.guard],
      executable: exe,
      args: a,
      workDir: s.path,
      grace: grace,
      graceMax: graceMax,
      logPath: s.file('guard.log'),
    );
    addTearDown(() async {
      if (c.running) await c.kill();
    });
    final log = LineLog();
    c.lines.listen((l) => log.add(l.stderr ? 'ERR:${l.text}' : l.text), onDone: log.close);
    return (c, log);
  }

  test('commands and replies on the console (B-SESSION-19)', () async {
    final s = scenario('roundtrip');
    final (c, log) = await startServer(s);
    await log.waitFor('Done (');
    expect(c.running, isTrue);
    expect(c.serverPid, s.pidOf('server'));

    await c.send('list');
    await log.waitFor('There are 0 of a max of 20 players online: ');
    await c.send('fake:join Steve');
    await c.send('list');
    await log.waitFor('There are 1 of a max of 20 players online: Steve');
    await c.send('save-off');
    await log.waitFor('Automatic saving is now disabled');
    await c.send('save-all flush');
    await log.waitFor('Saved the game');
    await c.send('save-on');
    await log.waitFor('Automatic saving is now enabled');
    await c.send('fake:stderr warning');
    await log.waitFor('ERR:warning');
    await c.send('boh');
    await log.waitFor('Unknown or incomplete command');
    expect(() => c.send('a\nb'), throwsArgumentError);

    await c.stop();
    final e = await c.exit;
    expect(e.reason, GuardExit.stopped);
    expect(e.exitCode, 0);
    expect(c.running, isFalse);
    await log.done.future.timeout(const Duration(seconds: 5));
    await expectLater(c.send('list'), throwsA(isA<NotRunning>()));
  });

  test('clean stop: stop on the console, then empty tree', () async {
    final s = scenario('clean-stop');
    final (c, log) = await startServer(s, script: true, serverArgs: ['--grandchild']);
    await log.waitFor('Done (');
    expect(await s.waitFile('grandchild.pid'), isTrue);

    await c.stop();
    final e = await c.exit;
    expect(e.reason, GuardExit.stopped);
    expect(e.trigger, 'app');
    expect(e.forced, isFalse);
    expect(s.read('saved'), 'console');
    expect(log.lines, contains(endsWith('All dimensions are saved')));
    // the guard declares the end only once the tree is empty
    expect(await s.leftovers(), isEmpty);
  });

  test('stop also works if the server ignores SIGTERM (B-SESSION-20)', () async {
    final s = scenario('ignore-sigterm');
    final (c, log) = await startServer(s, script: true, serverArgs: ['--ignore-sigterm']);
    await log.waitFor('Done (');
    await c.stop();
    final e = await c.exit;
    expect(e.reason, GuardExit.stopped);
    expect(e.forced, isFalse);
    expect(s.read('saved'), 'console');
    expect(await s.leftovers(), isEmpty);
  });

  test('server that ignores stop: tree killed after the grace', () async {
    final s = scenario('grace-kill');
    // macOS has no subreaper: a grandchild detached with setsid escapes, so
    // there it stays in the group
    final (c, log) = await startServer(
      s,
      script: true,
      grace: const Duration(seconds: 1),
      serverArgs: ['--ignore-stop', Platform.isMacOS ? '--grandchild' : '--grandchild-detached'],
    );
    await log.waitFor('Done (');
    expect(await s.waitFile('grandchild.pid'), isTrue);
    final sw = Stopwatch()..start();
    await c.stop();
    final e = await c.exit;
    expect(e.reason, GuardExit.killed);
    expect(e.forced, isTrue);
    expect(sw.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 900)));
    expect(sw.elapsed, lessThan(const Duration(seconds: 15)));
    expect(s.has('saved'), isFalse);
    expect(await s.waitNoLeftovers(), isEmpty);
  });

  test('G-15 server saving for a long time after stop: grace restarts at every line', () async {
    final s = scenario('long-stop');
    // 3 s of saving with one line every 200 ms, 1 s grace
    final (c, log) = await startServer(
      s,
      script: true,
      grace: const Duration(seconds: 1),
      serverArgs: ['--stop-ms', '3000', '--stop-progress-ms', '200'],
    );
    await log.waitFor('Done (');
    await c.stop();
    final e = await c.exit;
    expect(e.reason, GuardExit.stopped);
    expect(e.forced, isFalse);
    expect(s.read('saved'), 'console');
    expect(await s.leftovers(), isEmpty);
  });

  test('G-15 server writing without stopping: kill at the grace cap', () async {
    final s = scenario('long-stop-cap');
    final (c, log) = await startServer(
      s,
      script: true,
      grace: const Duration(seconds: 1),
      graceMax: const Duration(seconds: 2),
      serverArgs: ['--stop-ms', '60000', '--stop-progress-ms', '200'],
    );
    await log.waitFor('Done (');
    final sw = Stopwatch()..start();
    await c.stop();
    final e = await c.exit;
    expect(e.reason, GuardExit.killed);
    expect(sw.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 1900)));
    expect(sw.elapsed, lessThan(const Duration(seconds: 15)));
    expect(s.has('saved'), isFalse);
    expect(await s.waitNoLeftovers(), isEmpty);
  });

  test('script waiting for a key after the server (run.bat pause): immediate clean stop', () async {
    final s = scenario('pause-script');
    final (c, log) = await startServer(s, pause: true, grace: const Duration(seconds: 20));
    await log.waitFor('Done (');
    final sw = Stopwatch()..start();
    await c.stop();
    final e = await c.exit;
    // the stdin closed after "stop" ends the wait for a key
    expect(e.reason, GuardExit.stopped);
    expect(e.forced, isFalse);
    expect(sw.elapsed, lessThan(const Duration(seconds: 10)));
    expect(s.read('saved'), 'console');
    expect(await s.waitNoLeftovers(), isEmpty);
  });

  test('immediate kill of the tree', () async {
    final s = scenario('kill');
    final (c, log) = await startServer(s, script: true, serverArgs: ['--grandchild']);
    await log.waitFor('Done (');
    expect(await s.waitFile('grandchild.pid'), isTrue);
    final sw = Stopwatch()..start();
    await c.kill();
    final e = await c.exit;
    expect(e.reason, GuardExit.killed);
    expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    expect(s.has('saved'), isFalse);
    expect(await s.waitNoLeftovers(), isEmpty);
  });

  test('server crash: exit code, then NotRunning (B-SESSION-18)', () async {
    final s = scenario('crash');
    final (c, log) = await startServer(s);
    await log.waitFor('Done (');
    await c.send('fake:crash 3');
    final e = await c.exit;
    expect(e.reason, GuardExit.exited);
    expect(e.exitCode, 3);
    expect(log.lines, contains('ERR:java.lang.IllegalStateException: fake crash'));
    expect(c.running, isFalse);
    await expectLater(c.send('list'), throwsA(isA<NotRunning>()));
    expect(await s.leftovers(), isEmpty);
  });

  test('console that does not read: send times out (B-SESSION-18)', () async {
    final s = scenario('send-timeout');
    final (c, log) = await startServer(s);
    await log.waitFor('Done (');
    await c.send('fake:freeze');
    // big lines until the pipe to the server fills up
    final big = 'say ${'x' * 16000}';
    Object? err;
    for (var i = 0; i < 400 && err == null; i++) {
      try {
        await c.send(big, timeout: const Duration(milliseconds: 500));
      } on Object catch (e) {
        err = e;
      }
    }
    expect(err, isA<SendTimeout>());
    expect(err, isA<TimeoutException>());
    // what arrives afterwards also expires, without blocking
    await expectLater(
      c.send('list', timeout: const Duration(milliseconds: 300)),
      throwsA(isA<SendTimeout>()),
    );
    expect(c.running, isTrue);
    await c.kill();
    expect((await c.exit).reason, GuardExit.killed);
    await expectLater(c.send('list'), throwsA(isA<NotRunning>()));
  });

  test('B-SESSION-16 a huge line without a newline does not grow the guard', () async {
    final s = scenario('flood');
    final (c, log) = await startServer(s);
    await log.waitFor('Done (');
    await c.send('fake:flood 200');
    await log.waitFor('FLOOD-END', const Duration(seconds: 60));
    // compared by length: a failure must not print the line
    expect(log.lines.singleWhere((l) => l.startsWith('xxx')).length, maxLineLength);
    if (Platform.isLinux) {
      final peak = RegExp(
        r'VmHWM:\s+(\d+) kB',
      ).firstMatch(File('/proc/${c.guardPid}/status').readAsStringSync())!;
      expect(int.parse(peak[1]!), lessThan(120 << 10), reason: 'peak memory of the guard, KiB');
    }
    await c.stop();
    expect((await c.exit).reason, GuardExit.stopped);
  });

  test('burst of lines: none lost, in order', () async {
    final s = scenario('burst');
    final (c, log) = await startServer(s);
    await log.waitFor('Done (');
    const n = 50000;
    await c.send('fake:burst $n 0');
    await log.waitFor('BURST-END', const Duration(seconds: 60));
    expect(_burstSeq(log.lines), List.generate(n, (i) => i));
    await c.stop();
    expect((await c.exit).reason, GuardExit.stopped);
  });

  test('paused listener: lines wait and are not lost', () async {
    final s = scenario('paused');
    final diag = <String>[];
    final c = await GuardClient.start(
      guard: [bin.guard],
      executable: bin.fakeServer,
      args: ['--state', s.path, '--stop-ms', '100'],
      workDir: s.path,
      onDiagnostic: diag.add,
    );
    addTearDown(() async {
      if (c.running) await c.kill();
    });
    final got = <String>[];
    final ready = Completer<void>();
    final end = Completer<void>();
    final sub = c.lines.listen((l) {
      got.add(l.text);
      if (l.text.contains('Done (') && !ready.isCompleted) ready.complete();
      if (l.text.startsWith('BURST-END')) end.complete();
    });
    await ready.future.timeout(const Duration(seconds: 20));
    sub.pause();
    // beyond GuardClient.maxBufferedLines: the client stops reading from the
    // guard, the guard accumulates and then throttles the server
    const n = 150000;
    await c.send('fake:burst $n 0');
    await Future<void>.delayed(const Duration(seconds: 3));
    final whilePaused = got.length;
    expect(got.where((l) => l.startsWith('BURST ')), isEmpty);
    sub.resume();
    await end.future.timeout(const Duration(seconds: 30));
    expect(got.length, greaterThan(whilePaused));
    expect(_burstSeq(got), List.generate(n, (i) => i));
    expect(diag, contains(contains('reading from the guard paused')));
    await c.stop();
    // from the first message to the last
    expect(diag.first, startsWith('server started: pid ${c.serverPid}'));
    expect(diag.last, 'server ended: stopped, code 0, trigger app');
  });

  test('guard killed: app fallback (POSIX) or job object (Windows)', () async {
    final s = scenario('guard-killed');
    final (c, log) = await startServer(s, script: true, serverArgs: ['--grandchild']);
    await log.waitFor('Done (');
    expect(await s.waitFile('grandchild.pid'), isTrue);
    await killHard(c.guardPid);
    final e = await c.exit.timeout(const Duration(seconds: 30));
    expect(e.reason, GuardExit.guardDied);
    if (!Platform.isWindows) {
      // SIGTERM to the group = JVM shutdown hook, that is, saving
      expect(s.read('saved'), 'sigterm');
    }
    expect(await s.waitNoLeftovers(), isEmpty);
  });

  group('S9 pid file', () {
    test('there while the server runs, gone after a clean stop', () async {
      final s = scenario('pid-file');
      final c = await GuardClient.start(
        guard: [bin.guard],
        executable: bin.fakeServer,
        args: ['--state', s.path, '--stop-ms', '400'],
        workDir: s.path,
        pidFile: s.file('guard.pid'),
      );
      addTearDown(() async {
        if (c.running) await c.kill();
      });
      c.lines.listen((_) {});
      final f = GuardPidFile.read(s.file('guard.pid'))!;
      expect((f.guard, f.server, f.app), (c.guardPid, c.serverPid, pid));
      expect(f.alive, isTrue);
      // the app of that session is alive: another session is playing here
      expect(await settleEarlierServer(s.file('guard.pid')), EarlierServer.running);
      expect(c.running, isTrue, reason: 'nothing touched');
      await c.stop();
      expect(s.has('guard.pid'), isFalse);
      expect(await settleEarlierServer(s.file('guard.pid')), EarlierServer.none);
    });

    test(
      'server orphaned by a dead guard: the next session stops it, with a save',
      testOn: '!windows',
      () async {
        final s = scenario('pid-orphan');
        // a guard with no app watching it (as if the app had died too)
        final g = await Process.start(bin.guard, [
          '--pid-file',
          s.file('guard.pid'),
          '--no-parent-watch',
          '--no-pdeathsig',
          '--cwd',
          s.path,
          '--',
          '/bin/sh',
          bin.startScript,
          bin.fakeServer,
          '--state',
          s.path,
          '--grandchild',
        ], workingDirectory: s.path);
        g.stdout.listen((_) {});
        g.stderr.listen((_) {});
        expect(await s.waitFile('grandchild.pid'), isTrue);
        await killHard(g.pid);
        await g.exitCode;
        expect(await s.leftovers(), isNotEmpty, reason: 'orphaned');
        final r = await settleEarlierServer(s.file('guard.pid'), wait: const Duration(seconds: 15));
        expect(r, EarlierServer.stopped);
        // SIGTERM to the group: for the JVM a shutdown hook, that is a save
        expect(s.read('saved'), 'sigterm');
        expect(await s.waitNoLeftovers(), isEmpty);
        expect(s.has('guard.pid'), isFalse);
      },
    );

    test('a stale file with nothing behind it is removed', () async {
      final s = scenario('pid-stale');
      // a process group that no longer exists
      final p = await Process.start(Platform.isWindows ? 'cmd' : 'true', [
        if (Platform.isWindows) ...['/c', 'exit'],
      ]);
      await p.exitCode;
      GuardPidFile(guard: p.pid, server: p.pid, app: pid).write(s.file('guard.pid'));
      expect(await settleEarlierServer(s.file('guard.pid')), EarlierServer.none);
      expect(s.has('guard.pid'), isFalse);
    });
  });

  test('impossible start: GuardStartFailed', () async {
    final s = scenario('start-failed');
    await expectLater(
      GuardClient.start(
        guard: [bin.guard],
        executable: s.file('does-not-exist'),
        args: const [],
        workDir: s.path,
      ),
      throwsA(isA<GuardStartFailed>()),
    );
    await expectLater(
      GuardClient.start(
        guard: [s.file('guard-does-not-exist')],
        executable: bin.fakeServer,
        args: const [],
        workDir: s.path,
      ),
      throwsA(isA<GuardStartFailed>()),
    );
  });

  test('SIGHUP ignored, SIGTERM to the guard = clean stop', testOn: '!windows', () async {
    final s = scenario('signals');
    final (c, log) = await startServer(s);
    await log.waitFor('Done (');
    Process.killPid(c.guardPid, ProcessSignal.sighup);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await c.send('list');
    await log.waitFor('There are 0');
    expect(c.running, isTrue);
    Process.killPid(c.guardPid, ProcessSignal.sigterm);
    final e = await c.exit;
    expect(e.reason, GuardExit.stopped);
    expect(e.trigger, 'sigterm');
    expect(s.read('saved'), 'console');
  });

  // The app dies without stopping the server: kill -9 (taskkill /F on
  // Windows) or a sudden exit. Every detection path is also tested alone.
  final variants = <(String, List<String>, String?, bool)>[
    ('all paths', [], null, true),
    ('exit without stop', [], null, false),
    ('stdin EOF only', ['--no-parent-watch', '--no-pdeathsig'], 'stdin-eof', true),
    ('parent check only', ['--no-stdin-eof', '--no-pdeathsig'], 'parent-dead', true),
    if (Platform.isLinux)
      ('PDEATHSIG only', ['--no-stdin-eof', '--no-parent-watch'], 'pdeathsig', true),
  ];
  for (final (name, guardArgs, trigger, hardKill) in variants) {
    test('app killed ($name): clean stop, no orphans', () async {
      final s = scenario('host-${name.replaceAll(' ', '-')}');
      final (exe, args) = bin.viaScript(['--state', s.path, '--stop-ms', '400', '--grandchild']);
      final host = await Process.start(bin.host, [
        '--guard',
        bin.guard,
        '--state',
        s.path,
        for (final g in guardArgs) ...['--guard-arg', g],
        '--log',
        s.file('guard.log'),
        '--',
        exe,
        ...args,
      ]);
      unawaited(host.stdout.drain<void>());
      unawaited(host.stderr.drain<void>());
      expect(await s.waitFile('ready'), isTrue, reason: 'tree did not start');
      expect(await s.waitFile('grandchild.pid'), isTrue);

      if (hardKill) {
        await killHard(host.pid);
      } else {
        host.stdin.writeln('quit');
      }
      await host.exitCode;
      expect(await s.waitFile('saved'), isTrue, reason: 'stop was not clean');
      expect(s.read('saved'), 'console');
      expect(await s.waitNoLeftovers(), isEmpty);
      // after the app's death what the guard did is read like the app's log
      final glog = [
        for (final l in readRecent(s.path, processes: ['guard'])) l.message,
      ];
      expect(glog.last, startsWith('server ended: stopped, code 0, trigger ${trigger ?? ''}'));
      // without the console, which is in the server's own log
      expect(glog.where((l) => l.contains('[Server thread')), isEmpty);
    });
  }
}

/// Sequence numbers of the `BURST <seq> <µs>` lines.
List<int> _burstSeq(List<String> lines) => [
  for (final l in lines)
    if (l.startsWith('BURST ')) int.parse(l.split(' ')[1]),
];
