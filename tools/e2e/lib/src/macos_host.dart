// macOS: the dmg copied to /Applications, MineSync.app opened through
// LaunchServices as Finder does, processes found with ps, the window read
// from CoreGraphics through JavaScript for Automation (bounds and owner need
// no Screen Recording or Accessibility permission).
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'host.dart';
import 'wait.dart';

final class MacosHost extends Host {
  MacosHost(super.cfg);

  static const launcherId = 'io.github.alesdrnz.minesync';
  static const appId = 'io.github.alesdrnz.minesyncDesktop';

  String get home => env['HOME']!;

  @override
  String get root => p.join(home, 'Library', 'Application Support', 'MineSync');

  @override
  String get configDir => root;

  final String bundle = '/Applications/MineSync.app';

  /// The Dart launcher, run by [stubExe].
  String get launcherExe => p.join(bundle, 'Contents', 'MacOS', 'minesync-launcher');

  /// The bundle's main executable: the native stub LaunchServices knows.
  String get stubExe => p.join(bundle, 'Contents', 'MacOS', 'MineSync');

  @override
  final WindowProbe windows = JxaProbe();

  /// Copies MineSync.app out of the dmg, as a user drags it. The bootstrap
  /// inside gets the quarantine attribute a browser download would give it:
  /// the launcher must not carry it into versions/ (the app would be
  /// translocated or blocked at every update).
  @override
  Future<void> install() async {
    final mnt = p.join(cfg.out, 'dmg');
    Directory(mnt).createSync(recursive: true);
    await _run('hdiutil', [
      'attach',
      '-nobrowse',
      '-readonly',
      '-noautoopen',
      '-mountpoint',
      mnt,
      cfg.package('.dmg'),
    ]);
    try {
      if (Directory(bundle).existsSync()) await _run('rm', ['-rf', bundle]);
      await _run('ditto', [p.join(mnt, 'MineSync.app'), bundle]);
    } finally {
      await Process.run('hdiutil', ['detach', mnt, '-force']);
    }
    await _run('xattr', [
      '-w',
      '-r',
      'com.apple.quarantine',
      '0081;${(DateTime.now().millisecondsSinceEpoch ~/ 1000).toRadixString(16)};Safari;',
      p.join(bundle, 'Contents', 'Resources', 'bootstrap'),
    ]);
  }

  /// Files under [dir] that carry the quarantine attribute.
  Future<List<String>> quarantined(String dir) async {
    final r = await Process.run('find', [dir, '-xattrname', 'com.apple.quarantine']);
    return const LineSplitter().convert(r.stdout as String);
  }

  @override
  /// Finder starts apps with stdio on /dev/null; plain `open` on a CI
  /// runner hands them its terminal, and the launcher then behaves as
  /// started from a shell (no dialogs).
  Future<void> launch({List<String> args = const []}) => _run('open', [
    ...['--stdin', '/dev/null', '--stdout', '/dev/null', '--stderr', '/dev/null'],
    bundle,
    if (args.isNotEmpty) ...['--args', ...args],
  ]);

  @override
  Future<String> processDump() async {
    final r = await Process.run('ps', ['-axww', '-o', 'pid=,ppid=,lstart=,command=']);
    return const LineSplitter()
        .convert(r.stdout as String)
        .where((l) => l.contains('MineSync') || l.contains('osascript'))
        .join('\n');
  }

  /// Reopens the running app as a click on its Dock icon does.
  Future<void> reopen() => _run('open', ['-b', appId]);

  Future<List<({int pid, String path})>> _processes() async {
    final r = await Process.run('ps', ['-axww', '-o', 'pid=,comm=']);
    return [
      for (final line in const LineSplitter().convert(r.stdout as String))
        if (RegExp(r'^\s*(\d+)\s+(.+)$').firstMatch(line) case final m?)
          (pid: int.parse(m[1]!), path: m[2]!.trim()),
    ];
  }

  @override
  Future<List<int>> launcherPids() async => [
    for (final x in await _processes())
      if (x.path == launcherExe) x.pid,
  ];

  /// Running stubs: one per MineSync.app LaunchServices counts as open.
  Future<List<int>> stubPids() async => [
    for (final x in await _processes())
      if (x.path == stubExe) x.pid,
  ];

  @override
  Future<List<int>> otherPids() => stubPids();

  @override
  Future<List<int>> appPids() async {
    final dir = '${p.join(root, 'versions')}/';
    return [
      for (final x in await _processes())
        if (x.path.startsWith(dir) && x.path.endsWith('/Contents/MacOS/minesync_desktop')) x.pid,
    ];
  }

  @override
  Future<void> kill(int pid) async {
    await Process.run('kill', ['-9', '$pid']);
  }

  /// Asks the app to quit as Cmd+Q or "Quit" in the Dock does.
  Future<void> quit(int pid) => jxa('''
ObjC.import('AppKit');
var a = \$.NSRunningApplication.runningApplicationWithProcessIdentifier($pid);
if (a.isNil()) throw new Error('no application with pid $pid');
a.terminate;
''');

  /// Whether a launcher alert (osascript `display alert`) is up.
  Future<int?> fatalDialog() async {
    for (final x in await _processes()) {
      if (x.path == 'osascript' || x.path.endsWith('/osascript')) {
        final r = await Process.run('ps', ['-o', 'args=', '-p', '${x.pid}']);
        if ((r.stdout as String).contains('display alert')) return x.pid;
      }
    }
    return null;
  }

  /// Saves a screenshot of the main screen (best effort: the runner may
  /// refuse Screen Recording).
  Future<void> screenshot(String name) async {
    await Process.run('screencapture', ['-x', p.join(cfg.out, '$name.png')]);
  }
}

Future<void> _run(String exe, List<String> args) async {
  final r = await Process.run(exe, args);
  if (r.exitCode != 0) {
    throw TestFailureText('$exe ${args.join(' ')} → ${r.exitCode}\n${r.stdout}${r.stderr}');
  }
}

/// Runs JavaScript for Automation; returns what it prints.
Future<String> jxa(String script) async {
  final r = await Process.run('osascript', ['-l', 'JavaScript', '-e', script]);
  if (r.exitCode != 0) throw TestFailureText('osascript failed: ${r.stderr}');
  // osascript prints the value of the last expression on stdout or stderr
  return '${r.stdout}'.trim();
}

final class JxaProbe implements WindowProbe {
  @override
  Future<AppWindow?> find(int pid) async {
    final out = await jxa('''
ObjC.import('AppKit');
ObjC.import('CoreGraphics');
var all = ObjC.deepUnwrap(ObjC.castRefToObject(
  \$.CGWindowListCopyWindowInfo(\$.kCGWindowListOptionAll, \$.kCGNullWindowID)));
var mine = all.filter(function (w) {
  return w.kCGWindowOwnerPID === $pid && w.kCGWindowLayer === 0 &&
    w.kCGWindowBounds.Width > 200 && w.kCGWindowBounds.Height > 200;
});
var screens = ObjC.unwrap(\$.NSScreen.screens).map(function (s) {
  var f = s.frame; return {x: f.origin.x, y: f.origin.y, w: f.size.width, h: f.size.height};
});
var mainH = screens[0].h;
var app = \$.NSRunningApplication.runningApplicationWithProcessIdentifier($pid);
var front = \$.NSWorkspace.sharedWorkspace.frontmostApplication;
JSON.stringify({
  windows: mine.map(function (w) { return {b: w.kCGWindowBounds, on: !!w.kCGWindowIsOnscreen}; }),
  // Cocoa counts y upwards from the bottom of the main screen, CoreGraphics
  // downwards from its top
  screens: screens.map(function (s) { return {x: s.x, y: mainH - s.y - s.h, w: s.w, h: s.h}; }),
  hidden: app.isNil() ? true : app.hidden,
  front: !front.isNil() && front.processIdentifier === $pid
});
''');
    final j = jsonDecode(out) as Map<String, Object?>;
    final ws = (j['windows']! as List).cast<Map<String, Object?>>();
    if (ws.isEmpty) return null;
    // the on-screen one if there is one (the others are hidden copies)
    final w = ws.firstWhere((w) => w['on'] == true, orElse: () => ws.first);
    final b = (w['b']! as Map).cast<String, num>();
    final rect = Rectangle<int>(
      b['X']!.round(),
      b['Y']!.round(),
      b['Width']!.round(),
      b['Height']!.round(),
    );
    final screens = [
      for (final s in (j['screens']! as List).cast<Map<String, Object?>>())
        Rectangle<int>(
          (s['x']! as num).round(),
          (s['y']! as num).round(),
          (s['w']! as num).round(),
          (s['h']! as num).round(),
        ),
    ];
    Rectangle<int> overlap(Rectangle<int> s) => s.intersection(rect) ?? const Rectangle(0, 0, 0, 0);
    screens.sort(
      (a, b) =>
          (overlap(b).width * overlap(b).height).compareTo(overlap(a).width * overlap(a).height),
    );
    final hidden = j['hidden'] == true;
    final on = w['on'] == true;
    return AppWindow(
      visible: on && !hidden,
      // a window off screen in an app that is not hidden is in the Dock
      minimized: !on && !hidden,
      rect: rect,
      screen: screens.first,
      foreground: j['front'] == true,
    );
  }

  @override
  Future<void> hide(int pid) => jxa('''
ObjC.import('AppKit');
\$.NSRunningApplication.runningApplicationWithProcessIdentifier($pid).hide;
''');

  /// Closing a window needs Accessibility, which CI cannot grant: the
  /// macOS checks quit through the application instead (Cmd+Q).
  @override
  Future<void> close(int pid) =>
      throw UnsupportedError('closing a window on macOS needs Accessibility');
}
