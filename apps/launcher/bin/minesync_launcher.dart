// MineSync launcher: AOT-compiled as `minesync-launcher` (Linux),
// `MineSync.exe` (Windows) or `MineSync` inside MineSync.app (macOS).
// See lib/src/launcher.dart and lib/src/layout.dart.
import 'dart:io';

import 'package:minesync_launcher/minesync_launcher.dart';

Future<void> main(List<String> args) async {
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
  exit(await l.run(args));
}
