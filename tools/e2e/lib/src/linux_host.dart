// Linux: the AppImage, extracted once (runners have no FUSE) and started as
// AppImage's runtime does, with its own XDG folders under the output folder.
// Under Xvfb there is no StatusNotifier host: this is the "no tray" desktop
// (GNOME without AppIndicator). Windows are not probed here.
import 'dart:io';

import 'package:path/path.dart' as p;

import 'host.dart';

final class LinuxHost extends Host {
  LinuxHost(super.cfg);

  late final String home = p.join(cfg.out, 'home');
  late final String appDir = p.join(cfg.out, 'appimage', 'squashfs-root');

  @override
  late final Map<String, String> env = {
    ...Platform.environment,
    'XDG_DATA_HOME': p.join(home, 'data'),
    'XDG_CONFIG_HOME': p.join(home, 'config'),
    'XDG_STATE_HOME': p.join(home, 'state'),
    'APPIMAGE': cfg.package('.AppImage'),
    'APPDIR': appDir,
  };

  @override
  String get root => p.join(env['XDG_DATA_HOME']!, 'MineSync');

  @override
  String get configDir => p.join(env['XDG_CONFIG_HOME']!, 'minesync');

  @override
  WindowProbe? get windows => null;

  @override
  Future<void> install() async {
    final dir = p.dirname(appDir);
    if (Directory(dir).existsSync()) Directory(dir).deleteSync(recursive: true);
    Directory(dir).createSync(recursive: true);
    final r = await Process.run(cfg.package('.AppImage'), [
      '--appimage-extract',
    ], workingDirectory: dir);
    if (r.exitCode != 0) throw StateError('AppImage extraction failed: ${r.stderr}');
  }

  var _launches = 0;

  /// The launcher's and the app's output go to `launch-<n>.{out,err}.log`: a crash
  /// before the app log opens (GTK, OpenGL) only says why there.
  @override
  Future<void> launch({List<String> args = const []}) async {
    final n = ++_launches;
    final proc = await Process.start(
      p.join(appDir, 'AppRun'),
      args,
      environment: env,
      includeParentEnvironment: false,
    );
    proc.stdout.pipe(File(p.join(cfg.out, 'launch-$n.out.log')).openWrite()).ignore();
    proc.stderr.pipe(File(p.join(cfg.out, 'launch-$n.err.log')).openWrite()).ignore();
  }

  Future<List<({int pid, String exe})>> _processes() async => [
    for (final d in Directory('/proc').listSync().whereType<Directory>())
      if (int.tryParse(p.basename(d.path)) case final pid?)
        if (_exe(d.path) case final exe?) (pid: pid, exe: exe),
  ];

  String? _exe(String procDir) {
    try {
      return Link(p.join(procDir, 'exe')).targetSync();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<List<int>> launcherPids() async {
    final run = File(p.join(appDir, 'AppRun'));
    if (!run.existsSync()) return const []; // not extracted yet
    final exe = run.resolveSymbolicLinksSync();
    return [
      for (final x in await _processes())
        if (x.exe == exe) x.pid,
    ];
  }

  @override
  Future<List<int>> appPids() async {
    final dir = '${p.join(root, 'versions')}/';
    return [
      for (final x in await _processes())
        if (x.exe.startsWith(dir) && p.basename(x.exe) == 'minesync_desktop') x.pid,
    ];
  }

  /// The processes, and the libraries the app cannot find (an app that
  /// exits with 127 at once is missing one).
  @override
  Future<String> processDump() async {
    final out = StringBuffer();
    for (final x in await _processes()) {
      if (x.exe.contains('MineSync') || x.exe.contains('squashfs-root')) {
        out.writeln('${x.pid} ${x.exe}');
      }
    }
    final versions = Directory(p.join(root, 'versions'));
    if (versions.existsSync()) {
      for (final d in versions.listSync().whereType<Directory>()) {
        final exe = p.join(d.path, 'minesync_desktop');
        if (!File(exe).existsSync()) continue;
        final r = await Process.run('ldd', [exe]);
        out
          ..writeln('ldd $exe:')
          ..writeln('${r.stdout}${r.stderr}');
      }
    }
    return out.toString();
  }

  @override
  Future<void> kill(int pid) async {
    Process.killPid(pid, ProcessSignal.sigkill);
  }
}
