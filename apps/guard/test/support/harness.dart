// Guard test support: compiling the binaries (once per run), state folders
// per scenario and finding leftover processes.
import 'dart:async';
import 'dart:io';

import 'package:minesync_guard/src/posix.dart' as px;
import 'package:minesync_guard/src/process_tree.dart';

String get _ext => Platform.isWindows ? '.exe' : '';

/// Binaries compiled with dart compile exe in a temporary folder.
final class Binaries {
  Binaries._(this.dir);

  final Directory dir;

  String get guard => _path('minesync_guard');
  String get fakeServer => _path('fake_minecraft');
  String get host => _path('host');

  /// Start script like a modpack's: sh/cmd stays the parent of the server (no
  /// exec), so the tree has one more level.
  String get startScript => _path(Platform.isWindows ? 'start.bat' : 'start.sh', ext: false);

  /// Start script that waits for a key at the end, like Forge and NeoForge
  /// run.bat files (`pause`): it reads stdin even after the server exits.
  String get pauseScript => _path(Platform.isWindows ? 'pause.bat' : 'pause.sh', ext: false);

  String _path(String n, {bool ext = true}) =>
      '${dir.path}${Platform.pathSeparator}$n${ext ? _ext : ''}';

  /// Command to start the fake server through the start script.
  (String, List<String>) viaScript(List<String> serverArgs, {bool pause = false}) {
    final script = pause ? pauseScript : startScript;
    return Platform.isWindows
        ? ('cmd.exe', ['/c', script, fakeServer, ...serverArgs])
        : ('/bin/sh', [script, fakeServer, ...serverArgs]);
  }

  static Future<Binaries> build() async {
    final dir = Directory.systemTemp.createTempSync('ms_guard_bin');
    final b = Binaries._(dir);
    final root = Directory.current.path; // dart test runs in the package folder
    final sep = Platform.pathSeparator;
    final sources = {
      b.guard: '$root${sep}bin${sep}minesync_guard.dart',
      b.fakeServer: '$root${sep}bin${sep}fake_minecraft.dart',
      b.host: '$root${sep}test${sep}support${sep}host.dart',
    };
    await Future.wait([
      for (final e in sources.entries)
        Process.run(Platform.resolvedExecutable, ['compile', 'exe', e.value, '-o', e.key]).then((
          r,
        ) {
          if (r.exitCode != 0) {
            throw StateError('compilation of ${e.value} failed:\n${r.stdout}\n${r.stderr}');
          }
        }),
    ]);
    if (Platform.isWindows) {
      File(b.startScript).writeAsStringSync('@echo off\r\n%*\r\n');
      File(b.pauseScript).writeAsStringSync('@echo off\r\n%*\r\npause\r\n');
    } else {
      File(b.startScript).writeAsStringSync('#!/bin/sh\n"\$@"\n');
      File(b.pauseScript).writeAsStringSync('#!/bin/sh\n"\$@"\nread x\n');
    }
    return b;
  }

  void dispose() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // on Windows an exe just closed may stay locked for a moment
    }
  }
}

/// State folder of a scenario: its path appears in the command line of every
/// process of the scenario, which is how orphans are found.
final class Scenario {
  Scenario(Directory root, String name)
    : dir = Directory('${root.path}${Platform.pathSeparator}$name')..createSync(recursive: true);

  final Directory dir;

  String get path => dir.path;
  String file(String n) => '$path${Platform.pathSeparator}$n';

  bool has(String n) => File(file(n)).existsSync();

  String? read(String n) {
    try {
      return File(file(n)).readAsStringSync().trim();
    } on FileSystemException {
      return null;
    }
  }

  int? pidOf(String n) => int.tryParse(read('$n.pid') ?? '');

  Future<bool> waitFile(String n, [Duration t = const Duration(seconds: 20)]) =>
      waitUntil(() => has(n), t);

  /// Live processes that have the state folder in their command line,
  /// excluding the test process.
  Future<List<int>> leftovers() async {
    if (Platform.isWindows) {
      final r = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        "Get-CimInstance Win32_Process | Where-Object { \$_.CommandLine -like '*$path*' "
            "-and \$_.ProcessId -ne \$PID } | ForEach-Object { \$_.ProcessId }",
      ]);
      return [
        for (final l in (r.stdout as String).split('\n'))
          if (int.tryParse(l.trim()) case final p? when p != pid && processAlive(p)) p,
      ];
    }
    return [
      for (final r in px.listProcesses(withArgs: true))
        if (!r.zombie && r.pid != pid && r.args.contains(path)) r.pid,
    ];
  }

  /// Waits until nothing of the scenario is left (besides [except]); returns
  /// what is left when time runs out.
  Future<List<int>> waitNoLeftovers({
    Duration t = const Duration(seconds: 15),
    Set<int> except = const {},
  }) async {
    final end = DateTime.now().add(t);
    var left = <int>[];
    do {
      left = (await leftovers()).where((p) => !except.contains(p)).toList();
      if (left.isEmpty) return left;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    } while (DateTime.now().isBefore(end));
    return left;
  }

  /// Kills everything left: tests must not leave processes behind.
  Future<void> cleanup() async {
    for (var round = 0; round < 3; round++) {
      final left = await leftovers();
      if (left.isEmpty) return;
      for (final p in left) {
        await killHard(p);
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }
}

/// Kill without appeal: SIGKILL, or taskkill /F on Windows.
Future<void> killHard(int p) async {
  if (Platform.isWindows) {
    await Process.run('taskkill', ['/F', '/PID', '$p']);
  } else {
    Process.killPid(p, ProcessSignal.sigkill);
  }
}

Future<bool> waitUntil(bool Function() cond, [Duration t = const Duration(seconds: 20)]) async {
  final end = DateTime.now().add(t);
  while (!cond()) {
    if (DateTime.now().isAfter(end)) return false;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  return true;
}

/// Collects a client's console lines into a list that can be queried.
final class LineLog {
  final List<String> lines = [];

  /// Completed when the lines stream closes.
  final Completer<void> done = Completer<void>();

  void close() {
    if (!done.isCompleted) done.complete();
  }

  final _waiters = <(bool Function(String), Completer<String>)>[];

  void add(String l) {
    lines.add(l);
    for (final w in [..._waiters]) {
      if (w.$1(l)) {
        _waiters.remove(w);
        w.$2.complete(l);
      }
    }
  }

  /// First line (already seen or future) that satisfies [test].
  Future<String> wait(bool Function(String) test, [Duration t = const Duration(seconds: 20)]) {
    for (final l in lines) {
      if (test(l)) return Future.value(l);
    }
    final c = Completer<String>();
    _waiters.add((test, c));
    return c.future.timeout(t);
  }

  Future<String> waitFor(String part, [Duration t = const Duration(seconds: 20)]) =>
      wait((l) => l.contains(part), t);

  @override
  String toString() => lines.join('\n');
}
