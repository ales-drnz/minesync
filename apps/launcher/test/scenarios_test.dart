// End-to-end update scenarios with real processes: launcher and fake app
// compiled AOT, in-process fake hub, kill midway, crash, hangs. Update
// scenarios (interrupted, tampered, to be cancelled) on Linux, Windows and
// macOS.
@Tags(['scenario'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:minesync_launcher/update.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support/fake_hub.dart';
import 'support/harness.dart';

late Harness h;
late FakeHub hub;

Future<Run> start(Install inst, {String mode = 'run', Map<String, String> env = const {}}) async =>
    Run(
      await Process.start(
        p.join(inst.root, launcherName),
        [],
        environment: {'MINESYNC_HUB': '${hub.url}', 'MINESYNC_APP_MODE': mode, ...env},
      ),
    );

Future<(int, String)> launch(
  Install inst, {
  String mode = 'run',
  Map<String, String> env = const {},
}) async {
  final r = await start(inst, mode: mode, env: env);
  final code = await r.proc.exitCode.timeout(const Duration(seconds: 120));
  await Future<void>.delayed(const Duration(milliseconds: 50)); // flush the pipes
  return (code, r.out.toString());
}

/// No effect: state, folders and tree of 1.0.0 as before.
Future<void> expectUntouched(Install inst, String before, String why) async {
  final s = await inst.readState();
  expect(s.current, '1.0.0', reason: why);
  expect(s.pending, isNull, reason: why);
  expect(await versionsOf(inst), ['1.0.0'], reason: why);
  expect(await treeHash(inst.versionDir('1.0.0')), before, reason: '$why: tree of 1.0.0');
  expect(await Directory(inst.downloadsDir).exists(), isFalse, reason: '$why: leftover downloads');
}

void main() {
  setUpAll(() async {
    h = await Harness.build();
    hub = await FakeHub.start(p.join(h.work, 'hub'));
  });
  tearDownAll(() async {
    await hub.close();
    await h.dispose();
  });

  test('update_ok: 1.0.0 -> 1.1.0 -> 1.2.0, launcher updated, cleanup', () async {
    final inst = await h.install('update_ok');
    await h.serve(hub, '1.1.0');
    var (code, out) = await launch(inst, mode: 'update');
    expect(code, 0, reason: out);
    expect(out, contains('[app 1.0.0] RESULT staged 1.1.0'));
    expect(out, contains('[app 1.1.0] healthy'));
    expect(out, contains('PROMOTED 1.1.0'));
    expect(hub.requested('/dl/update/$platform/manifest.json.sig'), isTrue);
    var s = await inst.readState();
    expect((s.current, s.previous, s.pending), ('1.1.0', '1.0.0', null));
    final st = await Process.run(p.join(inst.root, launcherName), ['--selftest']);
    expect(st.stdout as String, contains('build=2'));
    expect(await Directory('${inst.versionDir('1.1.0')}.partial').exists(), isFalse);

    await h.serve(hub, '1.2.0');
    (code, out) = await launch(inst, mode: 'update');
    s = await inst.readState();
    expect((code, s.current, s.previous), (0, '1.2.0', '1.1.0'), reason: out);
    expect(await versionsOf(inst), ['1.1.0', '1.2.0'], reason: 'only one previous kept');
    expect(await File(p.join(inst.root, '$launcherName.old')).exists(), isFalse);
    (code, out) = await launch(inst);
    expect(code, 0);
    expect(out, contains('[app 1.2.0] healthy'));
    expect(out, isNot(contains('trying')));
  });

  test('bad_signature: other key, modified manifest, unreadable signature', () async {
    final inst = await h.install('bad_signature');
    final before = await treeHash(inst.versionDir('1.0.0'));
    for (final rel in ['1.1.0-evil', '1.1.0-tampered', '1.1.0-garbagesig']) {
      await h.serve(hub, rel);
      final (code, out) = await launch(inst, mode: 'update');
      expect(code, 0, reason: rel);
      expect(out, contains('RESULT rejected-signature'), reason: rel);
      expect(hub.requested('.tar.gz'), isFalse, reason: '$rel: archive never downloaded');
      await expectUntouched(inst, before, rel);
    }
  });

  test('bad_hash: altered or truncated archive, wrong file hash', () async {
    final inst = await h.install('bad_hash');
    final before = await treeHash(inst.versionDir('1.0.0'));
    for (final rel in ['1.1.0-flipped', '1.1.0-truncated', '1.1.0-filehash']) {
      await h.serve(hub, rel);
      final (code, out) = await launch(inst, mode: 'update');
      expect(code, 0, reason: rel);
      expect(out, contains('RESULT rejected-hash'), reason: '$rel\n$out');
      expect(await Directory('${inst.versionDir('1.1.0')}.partial').exists(), isFalse);
      await expectUntouched(inst, before, rel);
    }
  });

  test('older_version: 0.9.0 or the same 1.0.0 are ignored', () async {
    final inst = await h.install('older');
    final before = await treeHash(inst.versionDir('1.0.0'));
    for (final rel in ['0.9.0', '1.0.0']) {
      await h.serve(hub, rel);
      final (code, out) = await launch(inst, mode: 'update');
      expect(code, 0);
      expect(out, contains('RESULT notNewer'), reason: rel);
      expect(hub.requested('.tar.gz'), isFalse, reason: rel);
      await expectUntouched(inst, before, rel);
    }
  });

  for (final phase in ['download', 'extract', 'commit']) {
    test('kill_$phase: blackout midway, the current one starts, the retry succeeds', () async {
      final inst = await h.install('kill_$phase');
      final before = await treeHash(inst.versionDir('1.0.0'));
      await h.serve(hub, '1.1.0');
      final r = await start(inst, mode: 'update', env: {'MINESYNC_TEST_HOOK': phase});
      final line = await r.waitLine(RegExp(r'HOOK \w+ pid=\d+'));
      // Equivalent to a blackout: SIGKILL to both the app and the launcher.
      Process.killPid(int.parse(line.split('=').last), ProcessSignal.sigkill);
      r.proc.kill(ProcessSignal.sigkill);
      await r.proc.exitCode;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final s0 = await inst.readState();
      final vs0 = await versionsOf(inst);
      expect((s0.current, s0.pending), ('1.0.0', null));
      final residue = switch (phase) {
        'download' => await Directory(inst.downloadsDir).exists(),
        'extract' => vs0.contains('1.1.0.partial'),
        _ => vs0.contains('1.1.0'),
      };
      expect(residue, isTrue, reason: 'the kill really happened midway: $vs0');
      expect(await treeHash(inst.versionDir('1.0.0')), before);

      var (code, out) = await launch(inst);
      expect(code, 0);
      expect(out, contains('[app 1.0.0] healthy'));
      expect(out, isNot(contains('trying')));

      (code, out) = await launch(inst, mode: 'update');
      final s = await inst.readState();
      expect((code, s.current), (0, '1.1.0'), reason: out);
      expect(await versionsOf(inst), ['1.0.0', '1.1.0']);
      expect(await Directory(inst.downloadsDir).exists(), isFalse);
    });
  }

  test('crash_rollback: the new one exits with 3 twice, back to 1.0.0', () async {
    final inst = await h.install('crash');
    await h.serve(hub, '1.5.0-crash');
    final (code, out) = await launch(inst, mode: 'update');
    expect(code, 0, reason: out);
    expect('attempt '.allMatches(out).length, 2);
    expect(out, contains('ROLLBACK'));
    expect(RegExp(r'ROLLBACK[\s\S]*\[app 1\.0\.0\] healthy').hasMatch(out), isTrue);
    expect(out, contains('[app 1.0.0] RESULT knownBad'), reason: '1.5.0 is not downloaded again');
    final s = await inst.readState();
    expect((s.current, s.pending), ('1.0.0', null));
    expect(s.bad, ['1.5.0']);
    final (code2, out2) = await launch(inst);
    expect(code2, 0);
    expect(out2, contains('[app 1.0.0] healthy'));
    expect(out2, isNot(contains('trying')));
  });

  test('hang_rollback: a timeout is one attempt, rollback after the last one', () async {
    final inst = await h.install('hang');
    await h.serve(hub, '1.6.0-hang');
    final (code, out) = await launch(inst, mode: 'update', env: {'MINESYNC_HEALTH_TIMEOUT_S': '3'});
    expect(code, 0, reason: out);
    expect(out, contains('1.6.0 started, waiting for the first frame'));
    expect(
      RegExp('TIMEOUT: 1.6.0 did not confirm the first frame within 3 s').allMatches(out).length,
      maxTrialAttempts,
      reason: out,
    );
    expect(out, contains('trying 1.6.0 (attempt 2/$maxTrialAttempts)'));
    expect(out, contains('ROLLBACK: 1.6.0 ran out of attempts'));
    expect(out, contains('[app 1.0.0] healthy'));
    final s = await inst.readState();
    expect(s.current, '1.0.0');
    expect(s.bad, ['1.6.0']);
  });

  test('slow_scan: the health timeout runs from the started marker', () async {
    // The exe takes 4 s to start (antivirus), longer than the 3 s health
    // timeout: before 0.1.8 this rolled back at the first try.
    final inst = await h.install('slowscan');
    await h.serve(hub, '1.7.0-slowscan');
    final (code, out) = await launch(
      inst,
      mode: 'update',
      env: {'MINESYNC_HEALTH_TIMEOUT_S': '3', 'MINESYNC_START_TIMEOUT_S': '20'},
    );
    expect(code, 0, reason: out);
    expect(out, contains('PROMOTED 1.7.0'));
    expect(out, isNot(contains('TIMEOUT')));
    final s = await inst.readState();
    expect((s.current, s.previous), ('1.7.0', '1.0.0'));
    expect(s.bad, isEmpty);
  });

  test('slow_scan past the start timeout: retried, then rolled back', () async {
    final inst = await h.install('slowscan_timeout');
    await h.serve(hub, '1.7.0-slowscan');
    final (code, out) = await launch(
      inst,
      mode: 'update',
      env: {'MINESYNC_HEALTH_TIMEOUT_S': '3', 'MINESYNC_START_TIMEOUT_S': '2'},
    );
    expect(code, 0, reason: out);
    expect(
      RegExp('TIMEOUT: 1.7.0 did not confirm the start within 2 s').allMatches(out).length,
      maxTrialAttempts,
      reason: out,
    );
    expect(out, contains('ROLLBACK: 1.7.0 ran out of attempts'));
    final s = await inst.readState();
    expect(s.current, '1.0.0');
    expect(s.bad, ['1.7.0']);
  });

  test('launcher_killed_during_trial: the counter persists, rollback at the third start', () async {
    final inst = await h.install('launcher_killed');
    await h.serve(hub, '1.6.0-hang');
    for (var i = 1; i <= 2; i++) {
      final r = await start(inst, mode: 'update');
      await r.waitLine(RegExp(r'\[app 1\.6\.0\] stuck'));
      final pidLine = await r.waitLine(RegExp(r'\[app 1\.6\.0\] started pid=\d+'));
      Process.killPid(int.parse(pidLine.split('=').last), ProcessSignal.sigkill);
      r.proc.kill(ProcessSignal.sigkill);
      await r.proc.exitCode;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final s = await inst.readState();
      expect((s.pending, s.pendingAttempts), ('1.6.0', i));
    }
    final (code, out) = await launch(inst);
    final s = await inst.readState();
    expect(code, 0, reason: out);
    expect(out, contains('ROLLBACK'));
    expect(out, contains('[app 1.0.0] healthy'));
    expect(s.current, '1.0.0');
    expect(s.bad, ['1.6.0']);
  });

  test('bootstrap: the newer package version gets installed', () async {
    final inst = await h.install('bootstrap', state: false);
    final boot = p.join(h.work, 'boot-1.2.0');
    await rmDir(boot);
    await copyDir(await h.bundle('1.2.0', 'ok'), boot);
    await File(p.join(h.rel('1.2.0'), 'manifest.json')).copy(p.join(boot, versionManifestName));
    // without state.json and without bootstrap: the present 1.0.0 is adopted
    var (code, out) = await launch(inst);
    expect(code, 0, reason: out);
    expect(out, contains('adopting the installed version 1.0.0'));
    expect((await inst.readState()).current, '1.0.0');
    // new package containing 1.2.0
    (code, out) = await launch(inst, env: {'MINESYNC_BOOTSTRAP_OVERRIDE': boot});
    expect(code, 0, reason: out);
    expect(out, contains('installing the package version 1.2.0'));
    expect(out, contains('[app 1.2.0] healthy'));
    final s = await inst.readState();
    expect((s.current, s.previous), ('1.2.0', '1.0.0'));
    expect(await treeHash(inst.versionDir('1.2.0')), await treeHash(boot));
  });

  test('second_launcher: starts the app as secondary, state unchanged', () async {
    final inst = await h.install('second');
    await h.serve(hub, null);
    // the first stays up until the test stops it
    final dir = await h.bundle('1.0.0', 'wait', launcher: h.launcherB1);
    await rmDir(inst.versionDir('1.0.0'));
    await copyDir(dir, inst.versionDir('1.0.0'));
    await File(
      p.join(h.rel('1.0.0'), 'manifest.json'),
    ).copy(p.join(inst.versionDir('1.0.0'), versionManifestName));
    final first = await start(inst);
    await first.waitLine(RegExp(r'\[app 1\.0\.0\] waiting'));
    final before = jsonEncode((await inst.readState()).toJson());
    final (code, out) = await launch(inst);
    expect(code, 0, reason: out);
    expect(out, contains('already running'));
    expect(out, contains('[app 1.0.0] secondary: exiting'));
    expect(jsonEncode((await inst.readState()).toJson()), before);
    first.proc.kill(ProcessSignal.sigkill);
    await first.proc.exitCode;
    // the first instance's app process (child) must be stopped by hand
    final pid = RegExp(r'started pid=(\d+)').firstMatch(first.out.toString())![1]!;
    Process.killPid(int.parse(pid), ProcessSignal.sigkill);
  });

  test('second_launcher_restart: an exit 75 from the secondary path is not lost', () async {
    final inst = await h.install('second_restart');
    await h.serve(hub, null);
    final dir = await h.bundle('1.0.0', 'wait', launcher: h.launcherB1);
    await rmDir(inst.versionDir('1.0.0'));
    await copyDir(dir, inst.versionDir('1.0.0'));
    await File(
      p.join(h.rel('1.0.0'), 'manifest.json'),
    ).copy(p.join(inst.versionDir('1.0.0'), versionManifestName));
    final first = await start(inst);
    await first.waitLine(RegExp(r'\[app 1\.0\.0\] waiting'));
    final firstApp = RegExp(r'started pid=(\d+)').firstMatch(first.out.toString())![1]!;

    // The second launcher's app becomes active and asks for a restart while
    // the first launcher goes away.
    final second = await start(inst, env: {'MINESYNC_SECONDARY_EXIT': '$exitRestart'});
    await second.waitLine(RegExp(r'secondary: exiting with 75'));
    first.proc.kill(ProcessSignal.sigkill);
    await first.proc.exitCode;
    Process.killPid(int.parse(firstApp), ProcessSignal.sigkill);

    await second.waitLine(RegExp('retrying'));
    // now it supervises: the app starts as the primary
    await second.waitLine(RegExp(r'\[app 1\.0\.0\] waiting'));
    final out = second.out.toString();
    expect(out, contains('the app asks for a restart while another launcher held the lock'));
    second.proc.kill(ProcessSignal.sigkill);
    await second.proc.exitCode;
    final pids = RegExp(r'started pid=(\d+)').allMatches(out).map((m) => int.parse(m[1]!));
    for (final pid in pids) {
      Process.killPid(pid, ProcessSignal.sigkill);
    }
  });
}
