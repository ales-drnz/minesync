// Fake app for the scenarios: same folder structure as a Flutter desktop
// bundle (exe + lib/ + data/). Version and behaviour are read from data/
// next to the executable, so a single binary serves all versions. Public key
// embedded at compile time as in the real app:
//   dart compile exe -DMINESYNC_UPDATE_PUBKEY=<base64> test/support/fake_app.dart
//
// From the launcher: MINESYNC_ROOT, MINESYNC_VERSION, MINESYNC_HEALTH_FILE,
// MINESYNC_STARTED_FILE, MINESYNC_SECONDARY. From the test: MINESYNC_HUB (hub URL),
// MINESYNC_APP_MODE = run | update, MINESYNC_TEST_HOOK = phase to stop at.
import 'dart:async';
import 'dart:io';

import 'package:minesync_launcher/update.dart';
import 'package:path/path.dart' as p;

const pubKey = String.fromEnvironment('MINESYNC_UPDATE_PUBKEY');

Future<void> main(List<String> args) async {
  final env = Platform.environment;
  final mode = env['MINESYNC_APP_MODE'] ?? 'run';
  final hub = Uri.parse(env['MINESYNC_HUB'] ?? 'http://127.0.0.1:1/');

  final dir = p.dirname(Platform.resolvedExecutable);
  final version = (await File(p.join(dir, 'data', 'version.txt')).readAsString()).trim();
  final behavior = (await File(p.join(dir, 'data', 'behavior.txt')).readAsString()).trim();
  void log(String s) => stdout.writeln('[app $version] $s');
  if (behavior == 'slowscan') {
    // Antivirus scanning the new exe: nothing of the app runs yet.
    await Future<void>.delayed(const Duration(seconds: 4));
  }
  final started = env['MINESYNC_STARTED_FILE'];
  if (started != null) await File(started).writeAsString(version, flush: true);
  log('started pid=$pid (behavior=$behavior, trial=${env['MINESYNC_TRIAL']})');

  if (env['MINESYNC_SECONDARY'] == '1') {
    // The real app here asks the active instance to show itself and exits.
    // MINESYNC_SECONDARY_EXIT: the app became the active instance after
    // all and exits with this code (75 = restart for an update).
    final code = int.tryParse(env['MINESYNC_SECONDARY_EXIT'] ?? '');
    if (code != null) {
      log('secondary: exiting with $code in 1 s');
      await Future<void>.delayed(const Duration(seconds: 1));
      exit(code);
    }
    log('secondary: exiting');
    exit(0);
  }
  if (behavior == 'crash') {
    log('crash at startup');
    exit(3);
  }
  if (behavior == 'hang') {
    log('stuck before confirming the start');
    await Future<void>.delayed(const Duration(days: 1)); // a Timer keeps the VM alive
  }
  if (behavior == 'wait') {
    log('waiting');
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await File(env['MINESYNC_HEALTH_FILE']!).writeAsString(version);
    await Future<void>.delayed(const Duration(days: 1));
  }
  // In the real app: after the first frame is drawn.
  await Future<void>.delayed(const Duration(milliseconds: 150));
  final health = env['MINESYNC_HEALTH_FILE'];
  if (health != null) await File(health).writeAsString(version, flush: true);
  log('healthy');

  if (mode != 'update') exit(0);
  final root = env['MINESYNC_ROOT']!;
  final phase = env['MINESYNC_TEST_HOOK'];
  Future<void> hook(String at) async {
    if (at != phase) return;
    stdout.writeln('HOOK $at pid=$pid');
    await stdout.flush();
    await Future<void>.delayed(const Duration(days: 1)); // stays here until killed
  }

  try {
    final (r, v) = await Stager(
      Install(root),
      version,
      pubKey,
      log: log,
      hook: hook,
    ).checkAndStage(hub.resolve('dl/'));
    log('RESULT ${r.name} $v');
    exit(r == UpdateOutcome.staged ? exitRestart : 0);
  } on SignatureException catch (e) {
    log('RESULT rejected-signature: $e');
  } on HashException catch (e) {
    log('RESULT rejected-hash: $e');
  } on UpdateException catch (e) {
    log('RESULT error: $e');
  }
  exit(0);
}
