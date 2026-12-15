// What a check needs from the operating system: install the package, start
// MineSync as a user does, find and stop its processes, look at its window.
// One implementation per OS (windows_host.dart, macos_host.dart,
// linux_host.dart); the checks themselves are in test/.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:minesync_launcher/minesync_launcher.dart' show crashNoteName;
import 'package:minesync_launcher/update.dart';
import 'package:ms_log/ms_log.dart' show logDir;
import 'package:path/path.dart' as p;

import 'config.dart';
import 'wait.dart';

/// The main window of the app as the system sees it.
final class AppWindow {
  AppWindow({
    required this.visible,
    required this.minimized,
    required this.rect,
    required this.screen,
    required this.foreground,
  });

  /// Shown on screen (not hidden, not minimized).
  final bool visible;
  final bool minimized;

  /// Outer frame, in screen coordinates.
  final Rectangle<int> rect;

  /// The screen the window is on (its full area).
  final Rectangle<int> screen;

  /// The window the user is typing in.
  final bool foreground;

  /// Whether [rect] lies on [screen], within [slack] pixels (Windows counts
  /// invisible resize borders in the frame).
  bool fitsScreen({int slack = 16}) =>
      rect.left >= screen.left - slack &&
      rect.top >= screen.top - slack &&
      rect.left + rect.width <= screen.left + screen.width + slack &&
      rect.top + rect.height <= screen.top + screen.height + slack;

  @override
  String toString() =>
      'window(visible: $visible, minimized: $minimized, rect: $rect, screen: $screen, '
      'foreground: $foreground)';
}

/// Reads and drives the app's window from outside the app.
abstract interface class WindowProbe {
  /// The main window of process [pid], or null if it has none (yet).
  Future<AppWindow?> find(int pid);

  /// Hides the app as the system tray or the menu bar would.
  Future<void> hide(int pid);

  /// Closes the window as its close button does.
  Future<void> close(int pid);
}

abstract class Host {
  Host(this.cfg);

  final E2eConfig cfg;

  /// Environment of every MineSync process started by the checks.
  Map<String, String> get env => Platform.environment;

  /// Install root of the launcher (`state.json`, `versions/`, `launcher.log`).
  String get root;

  /// The app's configuration folder (`config.json`).
  String get configDir;

  /// Window probe, or null where the checks do not look at windows.
  WindowProbe? get windows;

  /// Installs the package as a user would.
  Future<void> install();

  /// Starts MineSync as a user would (Start menu, Finder, AppImage);
  /// `--autostart` as the system does at login.
  Future<void> launch({List<String> args = const []});

  /// Running launchers and app processes of this installation.
  Future<List<int>> launcherPids();
  Future<List<int>> appPids();

  /// Other processes of MineSync that [stopAll] ends (the macOS stub).
  Future<List<int>> otherPids() async => const [];

  /// Kills one process at once (no clean exit).
  Future<void> kill(int pid);

  /// MineSync processes with their parents and command lines.
  Future<String> processDump() async => '';

  /// Copies what explains a failure into [E2eConfig.out]: logs, state,
  /// the processes running.
  Future<void> collect(String label) async {
    final dir = Directory(p.join(cfg.out, label))..createSync(recursive: true);
    try {
      File(p.join(dir.path, 'processes.txt')).writeAsStringSync(await processDump());
    } on Object catch (e) {
      File(p.join(dir.path, 'processes.txt')).writeAsStringSync('$e');
    }
    for (final f in [
      p.join(root, 'launcher.log'),
      p.join(root, 'state.json'),
      p.join(appLogDir, 'app.log'),
      p.join(configDir, 'config.json'),
      p.join(Directory.systemTemp.path, crashNoteName),
    ]) {
      if (File(f).existsSync()) File(f).copySync(p.join(dir.path, p.basename(f)));
    }
  }

  late final Install inst = Install(root);
  late final launcherLog = LogFile(p.join(root, 'launcher.log'));
  String get appLogDir => logDir(env);
  late final appLog = LogFile(p.join(appLogDir, 'app.log'));

  Future<InstallState> state() => inst.readState();

  /// Marks both logs: the next checks read what follows.
  void markLogs() {
    launcherLog.mark();
    appLog.mark();
  }

  /// The app process, once there is exactly one.
  Future<int> waitApp({Duration timeout = const Duration(seconds: 90)}) =>
      waitFor('one app process', () async {
        final pids = await appPids();
        return pids.length == 1 ? pids.single : null;
      }, timeout: timeout);

  /// Waits until version [v] has confirmed its first frame.
  Future<void> waitHealthy(String v, {Duration timeout = const Duration(seconds: 120)}) =>
      waitFor('healthy marker of $v', () {
        final f = File(inst.healthFile(v));
        return f.existsSync() && f.readAsStringSync().trim() == v;
      }, timeout: timeout);

  /// Removes every trace of an earlier check and installs the package.
  Future<void> freshInstall() async {
    await stopAll();
    for (final d in {root, configDir, appLogDir}) {
      if (Directory(d).existsSync()) Directory(d).deleteSync(recursive: true);
    }
    await install();
  }

  /// Stops every MineSync process and waits until none is left.
  Future<void> stopAll() async {
    for (final pid in [...await otherPids(), ...await launcherPids(), ...await appPids()]) {
      await kill(pid);
    }
    await waitFor('no MineSync process', () async {
      return (await launcherPids()).isEmpty &&
          (await appPids()).isEmpty &&
          (await otherPids()).isEmpty;
    }, timeout: const Duration(seconds: 30));
    // the launcher's lock files are released with the process
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }

  /// The window of [pid] once [ok] holds for it.
  Future<AppWindow> waitWindow(
    int pid,
    bool Function(AppWindow w) ok,
    String what, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    AppWindow? last;
    try {
      return await waitFor(what, () async {
        last = await windows!.find(pid);
        return last != null && ok(last!) ? last : null;
      }, timeout: timeout);
    } on Exception {
      throw TestFailureText('$what: last seen $last');
    }
  }

  /// Puts the window at [x], [y] with size [w] × [h] in the saved
  /// preferences, as if it had been closed there.
  void saveWindowBounds(int x, int y, int w, int h) {
    final f = File(p.join(configDir, 'config.json'));
    final j = f.existsSync()
        ? (jsonDecode(f.readAsStringSync()) as Map<String, Object?>)
        : <String, Object?>{};
    final prefs = (j['prefs'] as Map<String, Object?>?) ?? <String, Object?>{};
    prefs['window'] = {'x': x, 'y': y, 'w': w, 'h': h, 'maximized': false};
    j['prefs'] = prefs;
    f
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(j));
  }

  // --- versions ----------------------------------------------------------------

  /// Copies the installed version [from] as version [to], as if the app had
  /// downloaded and staged an update (the download and its signature are
  /// covered by the launcher's own tests).
  Future<void> cloneVersion(String from, String to) async {
    final src = inst.versionDir(from), dst = inst.versionDir(to);
    if (Directory(dst).existsSync()) Directory(dst).deleteSync(recursive: true);
    await copyTree(src, dst);
    final mf = File(p.join(dst, versionManifestName));
    final m = jsonDecode(mf.readAsStringSync()) as Map<String, Object?>;
    m['version'] = to;
    mf.writeAsStringSync(jsonEncode(m));
  }

  /// Copies a folder keeping links and permissions.
  Future<void> copyTree(String src, String dst) async {
    final r = Platform.isWindows
        ? await Process.run('robocopy', [src, dst, '/E', '/NFL', '/NDL', '/NJH', '/NJS', '/NP'])
        : await Process.run('cp', ['-a', src, dst]);
    // robocopy: 0-7 are success codes
    final ok = Platform.isWindows ? r.exitCode < 8 : r.exitCode == 0;
    if (!ok) throw StateError('copy $src → $dst failed (${r.exitCode}): ${r.stdout}${r.stderr}');
  }

  /// Replaces the executable of version [v] with bytes no system can run.
  Future<void> breakVersion(String v) async {
    final exe = File(await inst.entrypoint(v));
    exe.writeAsStringSync('not an executable\n');
  }

  /// Marks [v] as the update to try at the next start.
  Future<void> setPending(String v) => inst.withState((s) async {
    s
      ..pending = v
      ..pendingAttempts = 0;
    await inst.writeState(s);
  });
}
