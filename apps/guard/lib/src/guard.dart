// The guard: a small AOT process between the app and the Minecraft server.
//
//   app ──pipe (JSON lines)──▶ guard ──pipe──▶ sh/cmd ──▶ java (──▶ descendants)
//
// The server must never outlive the app. Clean stop ("stop" on the console,
// then kill of the tree after the grace) when:
//   1. the guard's stdin reaches EOF (the app died or closed the pipe);
//   2. the parent is gone (getppid changed on POSIX, parent handle signalled
//      on Windows with --parent-pid);
//   3. (Linux) the guard's PDEATHSIG (SIGUSR2) arrives and getppid changed;
//   4. SIGTERM (or SIGINT on POSIX) reaches the guard.
// SIGHUP is ignored: EOF and the parent check decide.
//
// Containment: own process group and PR_SET_CHILD_SUBREAPER (Linux),
// process group (macOS), kill-on-close Job Object (Windows), always
// enabled before starting the server.
//
// "Finished" means: direct child exited, its pipes closed and the tree
// empty. The guard does not die on an EPIPE; when the app is gone, the
// console goes to the --log file.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'lines.dart';
import 'pid_file.dart';
import 'process_tree.dart';
import 'protocol.dart';

/// Command-line options of the guard.
final class GuardOptions {
  GuardOptions({
    required this.command,
    this.grace = const Duration(seconds: 60),
    this.graceMax = const Duration(minutes: 10),
    this.poll = const Duration(milliseconds: 250),
    this.parentPid,
    this.stdinEof = true,
    this.parentWatch = true,
    this.selfPdeathsig = true,
    this.logPath,
    this.cwd,
    this.pidFile,
  });

  /// Server command and its arguments.
  final List<String> command;

  /// Maximum console silence after "stop": as long as the server prints
  /// lines (a big world saves for a long time) the wait restarts, then the
  /// tree is killed.
  final Duration grace;

  /// Cap on the wait after "stop", even if the server is still printing;
  /// never below [grace].
  final Duration graceMax;

  /// Interval of the parent check.
  final Duration poll;

  /// PID of the app: on Windows it is used to watch it, on POSIX to tell if
  /// it died before the guard started.
  final int? parentPid;

  // The next three options exist for diagnostics and tests, which exercise
  // each detection path on its own.
  final bool stdinEof;
  final bool parentWatch;
  final bool selfPdeathsig;

  /// Where to write the console when the app is gone.
  final String? logPath;

  /// Working directory of the server.
  final String? cwd;

  /// Where to record the guard, the server and the app while the server
  /// runs (see [GuardPidFile]); removed once the whole tree is gone. A new
  /// session reads it to find a server still alive from an earlier one.
  final String? pidFile;

  static const usage =
      'usage: minesync_guard [--grace S] [--grace-max S] [--parent-pid N] [--log FILE]\n'
      '                    [--cwd DIR] [--pid-file FILE] [--poll-ms N] [--no-stdin-eof]\n'
      '                    [--no-parent-watch] [--no-pdeathsig] -- command args...';

  /// Parses [a]; [FormatException] if it is not valid.
  static GuardOptions parse(List<String> a) {
    var grace = const Duration(seconds: 60);
    var graceMax = const Duration(minutes: 10);
    var poll = const Duration(milliseconds: 250);
    int? parentPid;
    var stdinEof = true, parentWatch = true, selfPdeathsig = true;
    String? logPath, cwd, pidFile;
    var command = const <String>[];
    String next(int i) {
      if (i >= a.length) throw FormatException('missing value for ${a[i - 1]}');
      return a[i];
    }

    for (var i = 0; i < a.length; i++) {
      switch (a[i]) {
        case '--grace':
          final s = double.parse(next(++i));
          if (s < 0) throw const FormatException('--grace is negative');
          grace = Duration(milliseconds: (s * 1000).round());
        case '--grace-max':
          final s = double.parse(next(++i));
          if (s < 0) throw const FormatException('--grace-max is negative');
          graceMax = Duration(milliseconds: (s * 1000).round());
        case '--poll-ms':
          poll = Duration(milliseconds: int.parse(next(++i)).clamp(10, 60000));
        case '--parent-pid':
          parentPid = int.parse(next(++i));
        case '--log':
          logPath = next(++i);
        case '--cwd':
          cwd = next(++i);
        case '--pid-file':
          pidFile = next(++i);
        case '--no-stdin-eof':
          stdinEof = false;
        case '--no-parent-watch':
          parentWatch = false;
        case '--no-pdeathsig':
          selfPdeathsig = false;
        case '--':
          command = a.sublist(i + 1);
          i = a.length;
        default:
          throw FormatException('unknown option ${a[i]}');
      }
    }
    if (command.isEmpty) throw const FormatException('missing server command');
    return GuardOptions(
      command: command,
      grace: grace,
      graceMax: graceMax,
      poll: poll,
      parentPid: parentPid,
      stdinEof: stdinEof,
      parentWatch: parentWatch,
      selfPdeathsig: selfPdeathsig,
      logPath: logPath,
      cwd: cwd,
      pidFile: pidFile,
    );
  }
}

/// Entry point of the binary: the guard must never die from an asynchronous
/// error (for example EPIPE after the app's death), because it would leave
/// the server orphaned.
void runGuard(List<String> argv) {
  final GuardOptions o;
  try {
    o = GuardOptions.parse(argv);
  } on FormatException catch (e) {
    stderr.writeln('minesync_guard: ${e.message}\n${GuardOptions.usage}');
    exit(GuardExitCode.usage);
  }
  Guard? g;
  runZonedGuarded(
    () {
      g = Guard(o);
      unawaited(g!.run());
    },
    (e, _) {
      g?._diag('unhandled error: $e');
    },
  );
}

/// A command waiting to be written to the server's stdin.
final class _Cmd {
  _Cmd(this.line, this.id, this.deadline, {this.closeAfter = false});
  final String line;
  final int? id;
  final DateTime? deadline;

  /// After this line the server's stdin is closed.
  final bool closeAfter;
}

/// The supervisor. One instance per process.
final class Guard {
  Guard(this._o);

  final GuardOptions _o;
  final ProcessTree _tree = ProcessTree();
  Process? _child;
  StreamSubscription<String>? _outSub, _errSub;

  bool _stopping = false;
  bool _forced = false;
  bool _gaveUp = false;
  bool _finishing = false;
  String? _trigger;
  int? _childExit;
  bool _outDone = false, _errDone = false;
  Timer? _graceTimer, _leftoverTimer, _finishPoll;

  /// When "stop" was sent and when the server printed its last line.
  DateTime? _stopAt;
  DateTime _lastOut = DateTime.now();

  // Output to the app: accumulated and written with one flush at a time. If
  // the app does not read, beyond [_outHigh] bytes we stop reading the server
  // (which then blocks on the console) instead of losing lines or growing
  // without limit; resumes below [_outLow].
  static const _outHigh = 8 << 20;
  static const _outLow = 1 << 20;
  final BytesBuilder _out = BytesBuilder(copy: false);
  bool _writerActive = false;
  bool _pipesPaused = false;
  bool _outBroken = false;
  bool _appGone = false;
  IOSink? _log;

  // Commands to the server, written one at a time.
  static const _maxQueued = 1024;
  final Queue<_Cmd> _cmds = Queue<_Cmd>();
  bool _writing = false;
  bool _stdinClosed = false;

  Future<void> run() async {
    unawaited(stdout.done.then<void>((_) {}, onError: (Object _) => _outBroken = true));

    final contain = _tree.contain(selfPdeathsig: _o.selfPdeathsig);
    _watchSignals();

    if (!_tree.watchParent(_o.parentPid)) {
      // the app died before the guard started: nothing is started
      _emit({'t': GuardMsg.exit, 'code': null, 'reason': ExitReason.parentDeadAtStart});
      await _flushAndExit(GuardExitCode.parentDead);
      return;
    }

    if (_stopping) {
      // SIGTERM arrived while starting: better not to start anything
      _emit({'t': GuardMsg.exit, 'code': null, 'reason': ExitReason.stopped, 'trigger': _trigger});
      await _flushAndExit(GuardExitCode.ok);
      return;
    }
    final Process c;
    try {
      c = await Process.start(_o.command.first, _o.command.sublist(1), workingDirectory: _o.cwd);
    } on Object catch (e) {
      _emit({'t': GuardMsg.exit, 'code': null, 'reason': ExitReason.startFailed, 'message': '$e'});
      await _flushAndExit(GuardExitCode.startFailed);
      return;
    }
    _child = c;
    _writePidFile(c.pid);
    _emit({'t': GuardMsg.started, 'pid': c.pid, 'guard': pid, 'contain': contain});
    if (_stopping) _armStop();

    unawaited(c.stdin.done.then<void>((_) {}, onError: (Object _) => _stdinClosed = true));
    _outSub = _pump(c.stdout, GuardMsg.out, () => _outDone = true);
    _errSub = _pump(c.stderr, GuardMsg.err, () => _errDone = true);
    unawaited(
      c.exitCode.then((code) {
        _childExit = code;
        _maybeFinish();
      }),
    );

    stdin
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
          _onAppLine,
          onDone: () {
            if (_o.stdinEof) _beginStop('stdin-eof');
          },
          onError: (Object _) {
            if (_o.stdinEof) _beginStop('stdin-error');
          },
        );

    if (_o.parentWatch) {
      Timer.periodic(_o.poll, (t) {
        if (!_tree.parentAlive()) {
          t.cancel();
          _parentGone('parent-dead');
        }
      });
    }
  }

  void _watchSignals() {
    // SIGHUP by default would kill the guard: EOF and the parent decide.
    ProcessSignal.sighup.watch().listen((_) => _diag('SIGHUP ignored'));
    if (Platform.isWindows) {
      // Ctrl+C in a console reaches all attached processes: the app decides
      // (it will ask for the stop), the guard must not die.
      ProcessSignal.sigint.watch().listen((_) => _diag('Ctrl+C ignored'));
      return;
    }
    ProcessSignal.sigterm.watch().listen((_) => _beginStop('sigterm'));
    ProcessSignal.sigint.watch().listen((_) => _beginStop('sigterm'));
    if (Platform.isLinux) {
      ProcessSignal.sigusr2.watch().listen((_) {
        if (!_tree.parentAlive()) {
          _parentGone('pdeathsig');
        } else {
          _diag('spurious PDEATHSIG (getppid unchanged): ignored');
        }
      });
    }
  }

  void _parentGone(String trigger) {
    _appGone = true;
    // nobody reads any more: the console goes to the log, the server must
    // not be slowed
    _resumePipes();
    _beginStop(trigger);
  }

  void _onAppLine(String line) {
    Object? m;
    try {
      m = jsonDecode(line);
    } on FormatException {
      m = null;
    }
    if (m is! Map) {
      _enqueue(line);
      return;
    }
    switch (m['t']) {
      case AppMsg.cmd:
        final ttl = m['ttl'];
        _enqueue(
          '${m['l'] ?? ''}',
          id: m['id'] is int ? m['id'] as int : null,
          ttl: ttl is int ? Duration(milliseconds: ttl) : null,
        );
      case AppMsg.stop:
        _beginStop('app');
      case AppMsg.kill:
        _beginStop('app-kill', hard: true);
      default:
        _diag('unknown message: ${m['t']}');
    }
  }

  void _enqueue(String line, {int? id, Duration? ttl, bool closeAfter = false}) {
    if (_cmds.length >= _maxQueued) {
      if (id != null) _emit({'t': GuardMsg.nack, 'id': id, 'why': 'full'});
      return;
    }
    _cmds.add(_Cmd(line, id, ttl == null ? null : DateTime.now().add(ttl), closeAfter: closeAfter));
    unawaited(_writeCommands());
  }

  /// Writes commands in order, one at a time: the ack goes out only when the
  /// line is in the server's pipe. If the server does not read, the flush
  /// stays pending and the commands behind it expire (nack "timeout")
  /// instead of going out late.
  Future<void> _writeCommands() async {
    if (_writing) return;
    _writing = true;
    while (_cmds.isNotEmpty) {
      final c = _cmds.removeFirst();
      final child = _child;
      if (child == null || _stdinClosed || _childExit != null) {
        _nack(c, 'closed');
        continue;
      }
      final d = c.deadline;
      if (d != null && DateTime.now().isAfter(d)) {
        _nack(c, 'timeout');
        continue;
      }
      try {
        child.stdin.add(utf8.encode('${c.line}\n'));
        await child.stdin.flush();
        if (c.id != null) _emit({'t': GuardMsg.ack, 'id': c.id});
        if (c.closeAfter) {
          _stdinClosed = true;
          unawaited(child.stdin.close().then<void>((_) {}, onError: (Object _) {}));
        }
      } on Object {
        _stdinClosed = true;
        _nack(c, 'closed');
      }
    }
    _writing = false;
  }

  void _nack(_Cmd c, String why) {
    if (c.id != null) _emit({'t': GuardMsg.nack, 'id': c.id, 'why': why});
  }

  StreamSubscription<String> _pump(Stream<List<int>> s, String tag, void Function() done) {
    return s
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const BoundedLineSplitter())
        .listen(
          (l) {
            _lastOut = DateTime.now();
            _emit({'t': tag, 'l': l, 'ts': _lastOut.millisecondsSinceEpoch});
          },
          onDone: () {
            done();
            _maybeFinish();
          },
          onError: (Object _) {},
        );
  }

  void _beginStop(String trigger, {bool hard = false}) {
    if (!_stopping) {
      _stopping = true;
      _trigger = trigger;
      _emit({'t': GuardMsg.state, 's': 'stopping', 'trigger': trigger});
      // before the server starts, run() takes care of it
      if (_child != null) _armStop();
    }
    if (_child == null) return;
    if (hard) _hardKill();
    _maybeFinish();
  }

  /// "stop" on the console, then the server's stdin is closed: after the stop
  /// no more commands are needed, and a script that waits for a key at the
  /// end (the `pause` in Forge and NeoForge run.bat files) gets EOF and exits
  /// instead of keeping the tree alive. The kill comes after
  /// [GuardOptions.grace] of console silence, or in any case after
  /// [GuardOptions.graceMax].
  void _armStop() {
    _enqueue('stop', closeAfter: true);
    _stopAt = _lastOut = DateTime.now();
    _armGrace(_o.grace);
  }

  void _armGrace(Duration after) {
    _graceTimer = Timer(after, () {
      final now = DateTime.now();
      final max = _o.graceMax > _o.grace ? _o.graceMax : _o.grace;
      final cap = _stopAt!.add(max);
      final quiet = _lastOut.add(_o.grace);
      if (quiet.isAfter(now) && cap.isAfter(now)) {
        // the server is still writing (save in progress): keep waiting
        _armGrace((quiet.isBefore(cap) ? quiet : cap).difference(now));
        return;
      }
      _diag('grace period expired: killing the tree');
      _hardKill();
    });
  }

  void _hardKill() {
    if (_forced) return;
    _forced = true;
    _tree.killAll();
    // repeated until the tree is empty: a fork in progress may escape the
    // first pass
    Timer.periodic(const Duration(milliseconds: 100), (t) {
      if (_tree.members().isEmpty) {
        t.cancel();
        _maybeFinish();
      } else if (t.tick > 100) {
        t.cancel();
        _gaveUp = true;
        _diag('tree not empty 10 s after the kill: exiting anyway');
        _maybeFinish();
      } else {
        _tree.killAll();
      }
    });
  }

  void _maybeFinish() {
    if (_finishing || _child == null) return;
    if (!_gaveUp) {
      if (_childExit == null || !_outDone || !_errDone) return;
      if (_tree.members().isNotEmpty) {
        // the direct child exited but something is left (java after sh, or a
        // grandchild): keep watching and, if nobody asked for the stop, ask
        // the console and then kill
        _finishPoll ??= Timer.periodic(const Duration(milliseconds: 200), (_) => _maybeFinish());
        if (!_stopping && _leftoverTimer == null) {
          _diag('the server exited but processes remain: stop, then kill');
          _enqueue('stop');
          final g = _o.grace < const Duration(seconds: 10) ? _o.grace : const Duration(seconds: 10);
          _leftoverTimer = Timer(g, _hardKill);
        }
        return;
      }
    }
    _finishing = true;
    _finishPoll?.cancel();
    _graceTimer?.cancel();
    _leftoverTimer?.cancel();
    final reason = !_stopping
        ? ExitReason.exited
        : _forced
        ? ExitReason.killed
        : ExitReason.stopped;
    _emit({
      't': GuardMsg.exit,
      'code': _childExit,
      'reason': reason,
      'trigger': _trigger,
      'forced': _forced,
      // processes still alive: the app stops what is left of the group
      if (_gaveUp) 'gaveUp': true,
    });
    // with processes left the file stays: they are still to be stopped
    if (!_gaveUp) _removePidFile();
    unawaited(_flushAndExit(GuardExitCode.ok));
  }

  void _writePidFile(int server) {
    final path = _o.pidFile;
    if (path == null) return;
    try {
      GuardPidFile(guard: pid, server: server, app: _o.parentPid).write(path);
    } on Object catch (e) {
      // only a help for the next session: the server runs anyway
      _diag('pid file not written: $e');
    }
  }

  void _removePidFile() {
    final path = _o.pidFile;
    if (path == null) return;
    try {
      File(path).deleteSync();
    } on Object {
      // already gone, or left: the next session finds nothing alive in it
    }
  }

  void _diag(String m) => _emit({'t': GuardMsg.diag, 'm': m});

  void _emit(Map<String, Object?> m) {
    final bytes = utf8.encode('${jsonEncode(m)}\n');
    if (_appGone || _outBroken) {
      _toLog(bytes);
      return;
    }
    _out.add(bytes);
    if (!_writerActive) {
      _writerActive = true;
      // one event-loop turn gathers several lines into a single write
      Timer.run(_writeOut);
    }
    if (_out.length > _outHigh && !_pipesPaused) {
      _pipesPaused = true;
      _outSub?.pause();
      _errSub?.pause();
    }
  }

  Future<void> _writeOut() async {
    while (_out.isNotEmpty) {
      final data = _out.takeBytes();
      if (_appGone || _outBroken) {
        _toLog(data);
        continue;
      }
      try {
        stdout.add(data);
        await stdout.flush();
      } on Object {
        _outBroken = true;
        _toLog(data);
      }
      if (_out.length < _outLow) _resumePipes();
    }
    _writerActive = false;
    _resumePipes();
  }

  void _resumePipes() {
    if (!_pipesPaused) return;
    _pipesPaused = false;
    _outSub?.resume();
    _errSub?.resume();
  }

  void _toLog(List<int> bytes) {
    final p = _o.logPath;
    if (p == null) return;
    try {
      _log ??= File(p).openWrite(mode: FileMode.append);
      _log!.add(bytes);
    } on Object {
      // the log is an aid, it must not stop anything
    }
  }

  Future<void> _flushAndExit(int code) async {
    final end = DateTime.now().add(const Duration(seconds: 2));
    while ((_writerActive || _out.isNotEmpty) && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    if (_out.isNotEmpty) _toLog(_out.takeBytes());
    try {
      if (!_outBroken && !_appGone) await stdout.flush().timeout(const Duration(seconds: 2));
    } on Object {
      // the app no longer reads: never mind
    }
    try {
      await _log?.close();
    } on Object {
      // same
    }
    exit(code);
  }
}
