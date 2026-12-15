// MineSync launcher: AOT-compiled as `minesync-launcher` (Linux),
// `MineSync.exe` (Windows) or `MineSync` inside MineSync.app (macOS).
// See lib/src/launcher.dart and lib/src/layout.dart.
import 'dart:async';
import 'dart:io';

import 'package:minesync_launcher/minesync_launcher.dart';

Future<void> main(List<String> args) async {
  Launcher? launcher;
  // An error nobody awaits (a write to a stdout that is not there) would end
  // the process with 255 and nothing in the log: it is logged instead, and
  // only an error before the launcher exists stops it.
  await runZonedGuarded(() => _main(args, (l) => launcher = l), (e, st) {
    final l = launcher;
    if (l != null) return l.log('UNCAUGHT: $e\n$st');
    crashNote('$e\n$st');
    exit(70);
  });
}

Future<void> _main(List<String> args, void Function(Launcher) started) async {
  if (args.contains('--selftest')) {
    stdout.writeln(selftestLine);
    exit(0);
  }
  final env = Platform.environment;
  // stdout is looked at only on macOS: elsewhere there may be no handle
  if (shouldDetach(macOS: Platform.isMacOS, env: env, stdout: stdoutReader)) {
    try {
      await Process.start(
        Platform.resolvedExecutable,
        args,
        environment: {...env, 'MINESYNC_DETACHED': '1'},
        mode: ProcessStartMode.detached,
      );
      exit(0);
    } on Object {
      // could not detach: go on here, as before
    }
  }
  final layout = LauncherLayout.detect(env, Platform.resolvedExecutable);
  int seconds(String key, int fallback) => int.tryParse(env[key] ?? '') ?? fallback;
  final l = Launcher(
    layout,
    healthTimeout: Duration(seconds: seconds('MINESYNC_HEALTH_TIMEOUT_S', 60)),
    startTimeout: Duration(seconds: seconds('MINESYNC_START_TIMEOUT_S', 180)),
  );
  started(l);
  exit(await l.run(args));
}
