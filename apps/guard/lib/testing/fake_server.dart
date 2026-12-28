// Fake Minecraft server for tests: mimics the vanilla server console well
// enough to exercise the guard and the session engine without Java. Started
// with `bin/fake_minecraft.dart` (or compiled with dart compile exe).
//
// Lines have the vanilla format `[HH:mm:ss] [Server thread/INFO]: ...`.
// On startup it prints "Starting minecraft server version ...", "Preparing
// level "world"" and then `Done (0.123s)! For help, type "help"`.
//
// Console commands (stdin):
//   stop            "Stopping the server", "Stopping server", "Saving players",
//                   "Saving worlds", wait of --stop-ms, "...All chunks are
//                   saved", "ThreadedAnvilChunkStorage: All dimensions are
//                   saved", then exit 0 (writes <state>/saved with "console")
//   save-off        "Automatic saving is now disabled" (or "Saving is already
//                   turned off")
//   save-on         "Automatic saving is now enabled" (or "Saving is already
//                   turned on")
//   save-all [flush] "Saving the game (this may take a moment!)", wait of
//                   --save-ms, "Saved the game"
//   list            "There are N of a max of M players online: a, b"
//   say MSG         "[Server] MSG"
//   other           "Unknown or incomplete command, see below for error" and
//                   "<--[HERE]"
// Control commands for tests (they do not exist in the real server):
//   fake:join NAME / fake:leave NAME   "NAME joined the game" / "NAME left the game"
//   fake:burst N [R]  N lines "BURST <seq> <epoch µs>" at R lines/s (0 or
//                   absent: full speed), then "BURST-END N <ms>"
//   fake:flood N    one line of N MiB of "x", then "FLOOD-END"
//   fake:stderr MSG one line on stderr
//   fake:crash [C]  fake stack trace on stderr and exit C (default 1)
//   fake:freeze     stops reading stdin forever (console blocked)
//
// Behaviour as vanilla: stdin EOF is ignored (writes <state>/stdin-eof);
// SIGTERM and SIGINT (POSIX) do the same stop as "stop", like the JVM
// shutdown hook (in <state>/saved: "sigterm"). A console write error (EPIPE)
// does not kill it.
//
// Options:
//   --state DIR            state files: server.pid, grandchild.pid, saved,
//                          stdin-eof (written atomically)
//   --grandchild           starts a grandchild that sleeps forever and is
//                          killed at the end of the stop
//   --grandchild-detached  same, but detached (setsid: leaves the group)
//   --ignore-stop          ignores "stop", SIGTERM and SIGINT (stuck server)
//   --ignore-sigterm       ignores only SIGTERM and SIGINT
//   --crash-on CMD         that command behaves like fake:crash
//   --stop-ms N            duration of the final save (default 1000)
//   --stop-progress-ms N   during the final save a "Saving chunks..." line
//                          every N ms (default 0: none)
//   --save-ms N            duration of save-all (default 100)
//   --startup-ms N         wait before "Done" (default 0)
//   --players a,b          players already connected
//   --max-players N        default 20
//   --mc-version V         default 1.21.4
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Starts the fake server with the options [args] (see the header).
void runFakeServer(List<String> args) {
  runZonedGuarded(() => unawaited(_FakeServer(_Opts.parse(args)).run()), (e, _) {
    // like the JVM (PrintStream ignores write errors): never die because of
    // a broken console
  });
}

final class _Opts {
  String? state;
  bool grandchild = false;
  bool grandchildDetached = false;
  bool grandchildMode = false;
  bool ignoreStop = false;
  bool ignoreSigterm = false;
  String? crashOn;
  int stopMs = 1000;
  int stopProgressMs = 0;
  int saveMs = 100;
  int startupMs = 0;
  List<String> players = [];
  int maxPlayers = 20;
  String version = '1.21.4';

  static _Opts parse(List<String> a) {
    final o = _Opts();
    for (var i = 0; i < a.length; i++) {
      switch (a[i]) {
        case '--state':
          o.state = a[++i];
        case '--grandchild':
          o.grandchild = true;
        case '--grandchild-detached':
          o.grandchild = true;
          o.grandchildDetached = true;
        case '--grandchild-mode':
          o.grandchildMode = true;
        case '--ignore-stop':
          o.ignoreStop = true;
        case '--ignore-sigterm':
          o.ignoreSigterm = true;
        case '--crash-on':
          o.crashOn = a[++i];
        case '--stop-ms':
          o.stopMs = int.parse(a[++i]);
        case '--stop-progress-ms':
          o.stopProgressMs = int.parse(a[++i]);
        case '--save-ms':
          o.saveMs = int.parse(a[++i]);
        case '--startup-ms':
          o.startupMs = int.parse(a[++i]);
        case '--players':
          o.players = a[++i].split(',').where((p) => p.isNotEmpty).toList();
        case '--max-players':
          o.maxPlayers = int.parse(a[++i]);
        case '--mc-version':
          o.version = a[++i];
      }
    }
    return o;
  }
}

/// Command that restarts this same program (JIT or compiled).
List<String> _selfCommand() {
  final exe = Platform.resolvedExecutable;
  final name = exe.split(RegExp(r'[/\\]')).last.toLowerCase();
  if (name == 'dart' || name == 'dart.exe') {
    return [exe, ...Platform.executableArguments, Platform.script.toFilePath()];
  }
  return [exe];
}

final class _FakeServer {
  _FakeServer(this.o);

  final _Opts o;
  late final Set<String> _players = {...o.players};
  bool _autosave = true;
  bool _stopping = false;
  int? _grandchild;
  StreamSubscription<String>? _stdin;

  Future<void> run() async {
    unawaited(stdout.done.then<void>((_) {}, onError: (Object _) {}));
    unawaited(stderr.done.then<void>((_) {}, onError: (Object _) {}));
    if (o.grandchildMode) {
      _writeState('grandchild.pid', '$pid');
      // the stubborn grandchild: reacts to nothing, just sleeps
      Timer.periodic(const Duration(hours: 1), (_) {});
      return;
    }
    _writeState('server.pid', '$pid');
    final sw = Stopwatch()..start();
    _info('Starting minecraft server version ${o.version}');
    _info('Loading properties');
    _info('Default game type: SURVIVAL');
    _info('Preparing level "world"');

    if (o.grandchild) {
      final self = _selfCommand();
      final args = [
        ...self.skip(1),
        '--grandchild-mode',
        if (o.state != null) ...['--state', o.state!],
      ];
      if (o.grandchildDetached) {
        final p = await Process.start(self.first, args, mode: ProcessStartMode.detached);
        _grandchild = p.pid;
      } else {
        final p = await Process.start(self.first, args);
        _grandchild = p.pid;
        unawaited(p.stdout.drain<void>());
        unawaited(p.stderr.drain<void>());
      }
    }

    if (!Platform.isWindows) {
      ProcessSignal.sigterm.watch().listen((_) => _signal('sigterm'));
      ProcessSignal.sigint.watch().listen((_) => _signal('sigterm'));
    }
    if (o.startupMs > 0) await Future<void>.delayed(Duration(milliseconds: o.startupMs));
    final secs = (sw.elapsedMilliseconds / 1000).toStringAsFixed(3);
    _info('Done (${secs}s)! For help, type "help"');

    _stdin = stdin
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
          _onCommand,
          onDone: () => _writeState('stdin-eof', DateTime.now().toIso8601String()),
          onError: (Object _) {},
        );
  }

  void _signal(String why) {
    if (o.ignoreStop || o.ignoreSigterm) {
      _warn('($why) ignored');
      return;
    }
    unawaited(_stop(why));
  }

  void _onCommand(String raw) {
    final cmd = raw.trim();
    if (cmd.isEmpty) return;
    if (o.crashOn != null && cmd == o.crashOn) {
      _crash(1);
      return;
    }
    final sp = cmd.indexOf(' ');
    final head = sp < 0 ? cmd : cmd.substring(0, sp);
    final rest = sp < 0 ? '' : cmd.substring(sp + 1).trim();
    switch (head) {
      case 'stop':
        if (o.ignoreStop) {
          _warn('stop ignored');
        } else {
          unawaited(_stop('console'));
        }
      case 'save-off':
        _info(_autosave ? 'Automatic saving is now disabled' : 'Saving is already turned off');
        _autosave = false;
      case 'save-on':
        _info(_autosave ? 'Saving is already turned on' : 'Automatic saving is now enabled');
        _autosave = true;
      case 'save-all':
        unawaited(_saveAll());
      case 'list':
        final names = _players.join(', ');
        _info('There are ${_players.length} of a max of ${o.maxPlayers} players online: $names');
      case 'say':
        _info('[Server] $rest');
      case 'fake:join':
        if (_players.add(rest)) _info('$rest joined the game');
      case 'fake:leave':
        if (_players.remove(rest)) _info('$rest left the game');
      case 'fake:burst':
        final f = rest.split(' ');
        unawaited(_burst(int.parse(f[0]), f.length > 1 ? int.parse(f[1]) : 0));
      case 'fake:flood':
        unawaited(_flood(int.parse(rest)));
      case 'fake:stderr':
        _err(rest);
      case 'fake:crash':
        _crash(int.tryParse(rest) ?? 1);
      case 'fake:freeze':
        _stdin?.pause();
      default:
        _info('Unknown or incomplete command, see below for error');
        _info('$cmd<--[HERE]');
    }
  }

  Future<void> _saveAll() async {
    _info('Saving the game (this may take a moment!)');
    await Future<void>.delayed(Duration(milliseconds: o.saveMs));
    _info('Saved the game');
  }

  Future<void> _stop(String why) async {
    if (_stopping) return;
    _stopping = true;
    _info('Stopping the server');
    _info('Stopping server');
    _info('Saving players');
    _info('Saving worlds');
    _info("Saving chunks for level 'ServerLevel[world]'/minecraft:overworld");
    if (o.stopProgressMs > 0) {
      final sw = Stopwatch()..start();
      while (sw.elapsedMilliseconds < o.stopMs) {
        await Future<void>.delayed(Duration(milliseconds: o.stopProgressMs));
        _info('Saving chunks for level \'ServerLevel[world]\'/minecraft:overworld');
      }
    } else {
      await Future<void>.delayed(Duration(milliseconds: o.stopMs));
    }
    _info('ThreadedAnvilChunkStorage (world): All chunks are saved');
    _info('ThreadedAnvilChunkStorage: All dimensions are saved');
    _writeState('saved', why);
    final g = _grandchild;
    if (g != null) Process.killPid(g, ProcessSignal.sigkill);
    await _flush();
    exit(0);
  }

  void _crash(int code) {
    _err('Exception in server tick loop');
    _err('java.lang.IllegalStateException: fake crash');
    _err('\tat net.minecraft.server.MinecraftServer.runServer(MinecraftServer.java:1)');
    unawaited(_flush().then((_) => exit(code)));
  }

  Future<void> _burst(int n, int rate) async {
    final sw = Stopwatch()..start();
    var i = 0;
    if (rate <= 0) {
      while (i < n) {
        final sb = StringBuffer();
        for (var k = 0; k < 1000 && i < n; k++, i++) {
          sb.writeln('BURST $i ${DateTime.now().microsecondsSinceEpoch}');
        }
        _write(stdout, sb.toString());
        await Future<void>.delayed(Duration.zero);
      }
    } else {
      // in 2 ms steps: emit what is due up to that instant
      while (i < n) {
        final due = (sw.elapsedMicroseconds * rate / 1e6).floor().clamp(0, n);
        if (due > i) {
          final sb = StringBuffer();
          for (; i < due; i++) {
            sb.writeln('BURST $i ${DateTime.now().microsecondsSinceEpoch}');
          }
          _write(stdout, sb.toString());
        }
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
    }
    _write(stdout, 'BURST-END $n ${sw.elapsedMilliseconds}\n');
  }

  Future<void> _flood(int mib) async {
    final piece = 'x' * (1 << 20);
    for (var i = 0; i < mib; i++) {
      _write(stdout, piece);
      await stdout.flush();
    }
    _write(stdout, '\n');
    _info('FLOOD-END');
  }

  void _writeState(String name, String content) {
    final dir = o.state;
    if (dir == null) return;
    try {
      final tmp = File('$dir${Platform.pathSeparator}.$name.tmp');
      tmp.writeAsStringSync(content, flush: true);
      tmp.renameSync('$dir${Platform.pathSeparator}$name');
    } on FileSystemException {
      // diagnostics for tests only
    }
  }

  static String _clock() {
    final t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '[${two(t.hour)}:${two(t.minute)}:${two(t.second)}]';
  }

  void _info(String m) => _write(stdout, '${_clock()} [Server thread/INFO]: $m\n');
  void _warn(String m) => _write(stdout, '${_clock()} [Server thread/WARN]: $m\n');
  void _err(String m) => _write(stderr, '$m\n');

  void _write(IOSink s, String text) {
    try {
      s.write(text);
    } on Object {
      // broken console: ignored, like the JVM
    }
  }

  Future<void> _flush() async {
    for (final s in [stdout, stderr]) {
      try {
        await s.flush().timeout(const Duration(seconds: 2));
      } on Object {
        // same
      }
    }
  }
}
