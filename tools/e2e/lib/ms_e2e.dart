/// End-to-end checks of the installed packages: the OS-level driver used by
/// the tests in test/. See README.md.
library;

import 'dart:io';

import 'src/config.dart';
import 'src/host.dart';
import 'src/linux_host.dart';
import 'src/macos_host.dart';
import 'src/windows_host.dart';

export 'package:minesync_launcher/update.dart' show Install, InstallState, versionManifestName;
export 'package:minesync_launcher/minesync_launcher.dart' show crashNoteName;

export 'src/config.dart';
export 'src/host.dart';
export 'src/linux_host.dart';
export 'src/macos_host.dart';
export 'src/wait.dart';
export 'src/windows_host.dart';

/// The driver for the operating system the checks run on.
Host hostFor(E2eConfig cfg) {
  if (Platform.isWindows) return WindowsHost(cfg);
  if (Platform.isMacOS) return MacosHost(cfg);
  return LinuxHost(cfg);
}
