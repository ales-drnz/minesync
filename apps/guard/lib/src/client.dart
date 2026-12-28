// App side of the guard: starts the binary, speaks the JSON-lines protocol
// and gives the session engine console lines, commands, stop and kill.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'guard_log.dart';
import 'posix.dart' as px;
import 'protocol.dart';

/// One line of the server console.
final class ConsoleLine {
  const ConsoleLine(this.text, {required this.stderr, required this.at});

  /// Text without the line ending.
  final String text;

  /// True if the line comes from the server's stderr.
  final bool stderr;

  /// When the guard read it from the server.
  final DateTime at;

  @override
  String toString() => stderr ? '[err] $text' : text;
}

/// How the server ended.
final class GuardExit {
  const GuardExit({
    required this.exitCode,
    required this.reason,
    this.trigger,
    this.forced = false,
    this.message,
  });

  /// The server exited on its own (crash, or "stop" sent as a command).
  static const exited = 'exited';

  /// Stop requested (by [GuardClient.stop], or by the guard because the app
  /// vanished or it received SIGTERM) and the server exited within the grace.
  static const stopped = 'stopped';

  /// Tree killed: [GuardClient.kill] or grace expired.
  static const killed = 'killed';

  /// The guard died without saying how it ended; the app stopped its process
  /// group (POSIX) or the job took care of it (Windows).
  static const guardDied = 'guardDied';

  /// The server (or the guard itself) did not start.
  static const startFailed = 'startFailed';

  /// Exit code of the process started by the guard (the script or java); null
  /// if unknown.
  final int? exitCode;

  /// One of [exited], [stopped], [killed], [guardDied], [startFailed].
  final String reason;

  /// What started the stop, if there was one: `app`, `app-kill`,
  /// `stdin-eof`, `parent-dead`, `pdeathsig`, `sigterm`.
  final String? trigger;

  /// True if at least one process of the tree was killed.
  final bool forced;

  /// Plain-text detail (for example the start error).
  final String? message;

  @override
  String toString() =>
      'GuardExit($reason, code: $exitCode'
      '${trigger == null ? '' : ', trigger: $trigger'}${forced ? ', forced' : ''}'
      '${message == null ? '' : ', $message'})';
}

/// The server is not (or no longer) running.
final class NotRunning implements Exception {
  const NotRunning();

  @override
  String toString() => 'NotRunning: the server is not running';
}

/// The server console did not accept the command in time (a server that does
/// not read stdin): the command was not sent.
final class SendTimeout extends TimeoutException {
  SendTimeout(this.command, Duration timeout)
    : super('server console blocked: command not sent', timeout);

  final String command;
}

/// The guard or the server did not start.
final class GuardStartFailed implements Exception {
  const GuardStartFailed(this.message);
  final String message;

  @override
  String toString() => 'GuardStartFailed: $message';
}

/// The Minecraft server started through the guard.
///
/// Console lines: [lines] delivers every line, in order, without losing any.
/// Lines the listener has not taken yet stay in a client buffer up to
/// [maxBufferedLines]; beyond that, the client stops reading from the guard
/// until the listener drops below half. At that point the guard accumulates
/// too (up to a few MiB) and then stops reading the server, which blocks on
/// the console as with a slow terminal: things slow down, nothing is lost and
/// memory stays bounded. While reading is paused, the outcomes of [send] and
/// the end of the server also arrive late, so whoever uses the client must
/// listen to [lines] (even just to discard them).
final class GuardClient {
  GuardClient._(this._proc, this._grace, this._graceMax, this._onDiagnostic);

  /// Lines kept by the client for a slow or absent listener.
  static const maxBufferedLines = 100000;

  /// Starts the guard and, through it, [executable] with [args] in [workDir].
  ///
  /// [guard] is the guard command: `[exePath]` for the compiled binary, or
  /// `[dartExe, 'run', '<path>/bin/minesync_guard.dart']` in development and
  /// in tests. Use absolute paths: guard and server start in [workDir].
  /// [env] is added to the current environment and reaches the server.
  /// [grace] is the console silence after "stop" beyond which the tree is
  /// killed (restarts at every server line), [graceMax] the cap on that wait
  /// even if the server is still writing. [onDiagnostic] receives what the
  /// guard and the client do, one plain line at a time, from the start of the
  /// server on (a failed start included): it is for the log. [logPath] is the
  /// file where the guard writes the same once the app is gone. [pidFile] is where the guard records the running tree
  /// (see [settleEarlierServer]).
  ///
  /// Completes when the server has started; [GuardStartFailed] if it does not.
  static Future<GuardClient> start({
    required List<String> guard,
    required String executable,
    required List<String> args,
    required String workDir,
    Map<String, String>? env,
    Duration grace = const Duration(seconds: 60),
    Duration graceMax = const Duration(minutes: 10),
    void Function(String line)? onDiagnostic,
    String? logPath,
    String? pidFile,
  }) async {
    if (guard.isEmpty) throw ArgumentError.value(guard, 'guard', 'empty command');
    final argv = [
      ...guard.skip(1),
      '--parent-pid',
      '$pid',
      '--grace',
      '${grace.inMilliseconds / 1000}',
      '--grace-max',
      '${graceMax.inMilliseconds / 1000}',
      if (logPath != null) ...['--log', logPath],
      if (pidFile != null) ...['--pid-file', pidFile],
      '--cwd',
      workDir,
      '--',
      executable,
      ...args,
    ];
    final Process p;
    try {
      p = await Process.start(guard.first, argv, workingDirectory: workDir, environment: env);
    } on ProcessException catch (e) {
      throw GuardStartFailed('guard could not be started: ${e.message}');
    }
    final c = GuardClient._(p, grace, graceMax > grace ? graceMax : grace, onDiagnostic);
    c._listen();
    try {
      await c._started.future.timeout(const Duration(seconds: 30));
    } on TimeoutException {
      c._killRequested = true;
      c._killGuardProcess();
      await c.exit;
      throw const GuardStartFailed('the guard did not start the server within 30 s');
    }
    return c;
  }

  final Process _proc;
  final Duration _grace;
  final Duration _graceMax;
  final void Function(String line)? _onDiagnostic;
  final Completer<void> _started = Completer<void>();
  final Completer<GuardExit> _exit = Completer<GuardExit>();
  final Map<int, Completer<void>> _pending = {};
  int _nextId = 0;
  int? _serverPid;
  int? _guardPid;
  bool _running = false;
  bool _killRequested = false;
  Map<Object?, Object?>? _exitMsg;
  bool _procExited = false;
  int? _procCode;
  bool _stdoutDone = false;
  final StringBuffer _stderrTail = StringBuffer();
  Timer? _watchdog;

  late final StreamSubscription<String> _up;
  bool _upPaused = false;
  final Queue<ConsoleLine> _queue = Queue<ConsoleLine>();
  bool _cancelled = false;
  bool _draining = false;
  late final StreamController<ConsoleLine> _lines = StreamController<ConsoleLine>(
    sync: true,
    onListen: () => scheduleMicrotask(_drain),
    onResume: () => scheduleMicrotask(_drain),
    onCancel: () {
      _cancelled = true;
      _queue.clear();
      _resumeUp();
    },
  );

  /// Every console line, in order (single-listener stream). Closes after the
  /// last line, when the guard has finished.
  Stream<ConsoleLine> get lines => _lines.stream;

  /// True from the moment the server started until it ends.
  bool get running => _running && _exitMsg == null && !_exit.isCompleted;

  /// PID of the process started by the guard (the script or java).
  int? get serverPid => _serverPid;

  /// PID of the guard.
  int get guardPid => _guardPid ?? _proc.pid;

  /// End of the server and its whole tree. Never fails.
  Future<GuardExit> get exit => _exit.future;

  /// Sends [command] to the server console.
  ///
  /// Completes when the line is in the server's stdin. [SendTimeout] if it
  /// does not get there within [timeout] (the command then never goes out),
  /// and [NotRunning] if the server is not running or ends first.
  Future<void> send(String command, {Duration timeout = const Duration(seconds: 5)}) async {
    if (command.contains('\n') || command.contains('\r')) {
      throw ArgumentError.value(command, 'command', 'a single line only');
    }
    if (!running) throw const NotRunning();
    final id = ++_nextId;
    final done = Completer<void>();
    _pending[id] = done;
    _write({'t': AppMsg.cmd, 'l': command, 'id': id, 'ttl': timeout.inMilliseconds});
    try {
      await done.future.timeout(timeout);
    } on TimeoutException {
      _pending.remove(id);
      if (!running) throw const NotRunning();
      throw SendTimeout(command, timeout);
    }
  }

  /// Clean stop: "stop" on the console and kill of the tree if the server
  /// stays silent for the grace (or exceeds the cap). Completes when the
  /// server has ended.
  Future<void> stop() async {
    if (_exit.isCompleted) return;
    _write({'t': AppMsg.stop});
    // if the guard does not answer, close it: behind it are the fallback on
    // the process group (POSIX) and the job (Windows)
    _watchdog ??= Timer(_graceMax + const Duration(seconds: 15), () {
      _killRequested = true;
      _killGuardProcess();
    });
    await exit;
  }

  /// Immediate kill of the server tree. Completes when it has ended.
  Future<void> kill() async {
    if (_exit.isCompleted) return;
    _killRequested = true;
    _write({'t': AppMsg.kill});
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 15), _killGuardProcess);
    await exit;
  }

  void _listen() {
    unawaited(_proc.stdin.done.then<void>((_) {}, onError: (Object _) {}));
    _proc.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen((s) {
      if (_stderrTail.length < 8192) _stderrTail.write(s);
    }, onError: (Object _) {});
    _up = _proc.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
          _onGuardLine,
          onDone: () {
            _stdoutDone = true;
            _maybeDone();
          },
          onError: (Object _) {},
        );
    unawaited(
      _proc.exitCode.then((code) {
        _procExited = true;
        _procCode = code;
        // the guard no longer writes: what is left in the pipe is small, but
        // it must be read anyway to reach the end
        _resumeUp();
        _maybeDone();
      }),
    );
  }

  void _onGuardLine(String line) {
    final Object? m;
    try {
      m = jsonDecode(line);
    } on FormatException {
      _diagLine('invalid line from the guard: $line');
      return;
    }
    if (m is! Map) return;
    switch (m['t']) {
      case GuardMsg.out || GuardMsg.err:
        final ts = m['ts'];
        _push(
          ConsoleLine(
            '${m['l'] ?? ''}',
            stderr: m['t'] == GuardMsg.err,
            at: ts is int ? DateTime.fromMillisecondsSinceEpoch(ts) : DateTime.now(),
          ),
        );
      case GuardMsg.ack:
        _pending.remove(m['id'])?.complete();
      case GuardMsg.nack:
        final c = _pending.remove(m['id']);
        if (c == null) return;
        if (m['why'] == 'closed') {
          c.completeError(const NotRunning());
        } else {
          c.completeError(TimeoutException('${m['why']}'));
        }
      case GuardMsg.started:
        _serverPid = m['pid'] as int?;
        _guardPid = m['guard'] as int?;
        _running = true;
        _diagLine(describeGuardMsg(m)!);
        if (!_started.isCompleted) _started.complete();
      case GuardMsg.state || GuardMsg.diag:
        _diagLine(describeGuardMsg(m)!);
      case GuardMsg.exit:
        _diagLine(describeGuardMsg(m)!);
        _exitMsg = m;
        _failPending();
    }
  }

  void _push(ConsoleLine l) {
    if (_cancelled) return;
    _queue.add(l);
    _drain();
    if (_queue.length >= maxBufferedLines && !_upPaused && !_procExited) {
      _upPaused = true;
      _up.pause();
      _diagLine('slow listener: reading from the guard paused');
    }
  }

  void _drain() {
    if (_draining) return;
    _draining = true;
    try {
      while (_queue.isNotEmpty && _lines.hasListener && !_lines.isPaused) {
        _lines.add(_queue.removeFirst());
      }
    } finally {
      _draining = false;
    }
    if (_queue.length < maxBufferedLines ~/ 2) _resumeUp();
    _maybeCloseLines();
  }

  void _resumeUp() {
    if (!_upPaused) return;
    _upPaused = false;
    _up.resume();
  }

  void _maybeCloseLines() {
    if (_exit.isCompleted && (_queue.isEmpty || _cancelled) && !_lines.isClosed) {
      unawaited(_lines.close());
    }
  }

  void _write(Map<String, Object?> m) {
    try {
      _proc.stdin.writeln(jsonEncode(m));
    } on Object {
      // guard already dead: _maybeDone notices
    }
  }

  void _killGuardProcess() {
    if (_procExited) return;
    _proc.kill(ProcessSignal.sigkill);
  }

  void _failPending() {
    for (final c in _pending.values) {
      c.completeError(const NotRunning());
    }
    _pending.clear();
  }

  void _diagLine(String s) => _onDiagnostic?.call(s);

  bool _finishing = false;

  Future<void> _maybeDone() async {
    if (_finishing || !_procExited || !_stdoutDone) return;
    _finishing = true;
    _watchdog?.cancel();
    _failPending();
    final m = _exitMsg;
    final GuardExit result;
    if (m != null) {
      if (m['gaveUp'] == true) {
        // the guard stopped killing the tree after 10 s and exited: on POSIX
        // what is left is still in its process group, and is stopped from
        // here as if the guard had died, straight with SIGKILL (the clean
        // stop was already asked)
        _diagLine('the guard gave up killing the server\'s processes');
        _killRequested = true;
        await _fallback();
      }
      final reason = switch (m['reason']) {
        ExitReason.startFailed || ExitReason.parentDeadAtStart => GuardExit.startFailed,
        final String r => r,
        _ => GuardExit.exited,
      };
      result = GuardExit(
        exitCode: m['code'] as int?,
        reason: reason,
        trigger: m['trigger'] as String?,
        forced: m['forced'] == true,
        message:
            m['message'] as String? ?? (reason == GuardExit.startFailed ? '${m['reason']}' : null),
      );
    } else {
      final tail = _stderrTail.toString().trim();
      _diagLine('guard exited with code $_procCode without an outcome');
      // also before "started": the guard may have died right after
      // starting the server
      await _fallback();
      result = GuardExit(
        exitCode: null,
        reason: _started.isCompleted ? GuardExit.guardDied : GuardExit.startFailed,
        forced: true,
        message: 'guard exited with code $_procCode${tail.isEmpty ? '' : ': $tail'}',
      );
    }
    _running = false;
    if (!_started.isCompleted) {
      _started.completeError(GuardStartFailed(result.message ?? result.reason));
      // start() picks up the error; this keeps it from being unhandled
      unawaited(_started.future.then<void>((_) {}, onError: (Object _) {}));
    }
    _exit.complete(result);
    _maybeCloseLines();
  }

  /// The guard died without an outcome: on POSIX its process group outlives
  /// it and is stopped from here (SIGTERM, which for the JVM means saving,
  /// then SIGKILL after the grace). On Windows the kill-on-close job has
  /// already taken the tree away with the guard's death.
  Future<void> _fallback() async {
    if (Platform.isWindows) return;
    final g = guardPid;
    if (px.groupMembers(g).isEmpty) return;
    _diagLine('fallback: ${_killRequested ? 'SIGKILL' : 'SIGTERM'} to group $g');
    px.kill(-g, _killRequested ? px.sigkill : px.sigterm);
    final end = DateTime.now().add(_killRequested ? const Duration(seconds: 2) : _grace);
    while (px.groupMembers(g).isNotEmpty && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (px.groupMembers(g).isNotEmpty) {
      _diagLine('fallback: SIGKILL to group $g');
      px.kill(-g, px.sigkill);
      final end2 = DateTime.now().add(const Duration(seconds: 5));
      while (px.groupMembers(g).isNotEmpty && DateTime.now().isBefore(end2)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }
}
