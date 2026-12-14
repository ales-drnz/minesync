// The log of a process: every `package:logging` record becomes a JSON line
// in `<process>.log`, written immediately (no buffer that a crash or an
// exit() would lose). Size-based rotation: <process>.log,
// <process>.1.log ... <process>.<keep-1>.log. One file per process, never
// shared: on Windows appending from several processes is unreliable, and
// Defender or the indexer keep freshly written files open.
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:logging/logging.dart';

import 'marker.dart';
import 'paths.dart';
import 'record.dart';
import 'redact.dart';

/// Level from `MINESYNC_LOG_LEVEL` (name of a [Level], lowercase or not).
Level? levelFromEnv(Map<String, String> env) {
  final v = env['MINESYNC_LOG_LEVEL']?.trim().toUpperCase();
  if (v == null || v.isEmpty) return null;
  if (v == 'DEBUG') return Level.FINE;
  if (v == 'ERROR') return Level.SEVERE;
  if (v == 'WARN') return Level.WARNING;
  for (final l in Level.LEVELS) {
    if (l.name == v) return l;
  }
  return null;
}

final class LogSystem {
  LogSystem._({
    required this.dir,
    required this.process,
    required this.session,
    required this.maxBytes,
    required this.keep,
    required this.redactor,
    required this.mirror,
  });

  static LogSystem? _current;

  /// The log started in this process, if any.
  static LogSystem? get current => _current;

  /// Starts the log of [process] (e.g. `app`, `launcher`, `guard`, `hub`) in
  /// [dir] (default: [logDir] of [env]) and hooks up `Logger.root`. It never
  /// throws: if the file does not open, the in-memory buffer (and
  /// [mirror]) remain. [mirror] receives every readable line (e.g. stderr).
  static LogSystem start({
    required String process,
    Map<String, String> env = const {},
    String? dir,
    Level? level,
    int maxBytes = 2 << 20,
    int keep = 5,
    Redactor? redactor,
    void Function(String line)? mirror,
  }) {
    // a second start in the same process detaches the previous one without
    // marking its exit as clean
    _current?._detach();
    final rnd = Random.secure();
    final session = List.generate(
      3,
      (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final s = LogSystem._(
      dir: dir ?? logDir(env),
      process: process,
      session: session,
      maxBytes: maxBytes,
      keep: keep,
      redactor: redactor ?? Redactor.fromEnv(env),
      mirror: mirror,
    );
    s._open(rotateAbove: maxBytes ~/ 4);
    Logger.root.level = level ?? levelFromEnv(env) ?? Level.INFO;
    s._sub = Logger.root.onRecord.listen(s._write);
    _current = s;
    return s;
  }

  final String dir;
  final String process;

  /// Short id of this run (6 hex digits), in every record.
  final String session;
  final int maxBytes;
  final int keep;
  final Redactor redactor;
  final void Function(String line)? mirror;

  final DateTime startedAt = DateTime.now();
  RandomAccessFile? _raf;
  int _size = 0;
  StreamSubscription<LogRecord>? _sub;
  SessionMarker? _marker;

  /// Last lines written (JSON), even if the file did not open.
  final _recent = <String>[];
  static const _recentMax = 1000;

  /// Last error opening or writing the file (shown in Diagnostica).
  Object? fileError;

  String get path => joinPath(dir, '$process.log');
  String rotated(int i) => joinPath(dir, '$process.$i.log');

  /// The last [n] lines of this process, from the in-memory buffer.
  List<LogLine> recent([int n = 200]) {
    final from = _recent.length > n ? _recent.length - n : 0;
    return [for (final l in _recent.sublist(from)) ?LogLine.tryParse(l)];
  }

  /// Marker of this run: tells the next start whether it closed badly.
  /// Returns the previous unclean shutdown, if there was one.
  UncleanExit? beginSession({String? version}) {
    final m = SessionMarker(dir, process);
    _marker = m;
    return m.begin(version: version, session: session);
  }

  void _open({required int rotateAbove}) {
    try {
      Directory(dir).createSync(recursive: true);
      final f = File(path);
      // a new session starts from an almost empty file, like the latest.log
      // of Minecraft launchers
      if (f.existsSync() && f.lengthSync() > rotateAbove) _rotate();
      _raf = File(path).openSync(mode: FileMode.append);
      _size = _raf!.lengthSync();
    } on FileSystemException catch (e) {
      fileError = e;
      _raf = null;
    }
  }

  void _rotate() {
    _raf?.closeSync();
    _raf = null;
    for (var i = keep - 1; i >= 1; i--) {
      final from = i == 1 ? path : rotated(i - 1);
      final to = rotated(i);
      if (!File(from).existsSync()) continue;
      _renameRetry(from, to);
    }
  }

  /// Rename by replacing; on Windows it retries if another process holds
  /// the file (antivirus, indexer).
  static void _renameRetry(String from, String to) {
    for (var attempt = 0; ; attempt++) {
      try {
        final t = File(to);
        if (Platform.isWindows && t.existsSync()) t.deleteSync();
        File(from).renameSync(to);
        return;
      } on FileSystemException {
        if (attempt >= 4) return; // continue on the old file
        sleep(Duration(milliseconds: 40 * (attempt + 1)));
      }
    }
  }

  void _write(LogRecord r) {
    final line = encodeRecord(
      r,
      process: process,
      pid: pid,
      session: session,
      redact: redactor.call,
    );
    _recent.add(line);
    if (_recent.length > _recentMax) _recent.removeRange(0, _recent.length - _recentMax);
    final m = mirror;
    if (m != null) {
      final h = LogLine.tryParse(line);
      if (h != null) m(h.human());
    }
    final raf = _raf;
    if (raf == null) return;
    try {
      final bytes = '$line\n';
      raf.writeStringSync(bytes);
      _size += bytes.length;
      if (_size > maxBytes) {
        _rotate();
        _open(rotateAbove: 1 << 62);
      }
    } on FileSystemException catch (e) {
      fileError = e;
    }
  }

  /// Closes the file and marks the exit as clean. To be called before
  /// exiting (even with exit()).
  void close() {
    _marker?.end();
    _marker = null;
    _detach();
  }

  void _detach() {
    unawaited(_sub?.cancel());
    _sub = null;
    try {
      _raf?.closeSync();
    } on FileSystemException {
      // already closed
    }
    _raf = null;
    if (identical(_current, this)) _current = null;
  }
}
