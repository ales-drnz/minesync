// Il log di un processo: ogni record di `package:logging` diventa una riga
// JSON in `<processo>.log`, scritta subito (niente buffer che un crash o un
// exit() perderebbero). Rotazione per dimensione: <processo>.log,
// <processo>.1.log … <processo>.<keep-1>.log. Un file per processo, mai
// condiviso: su Windows l'append da più processi non è affidabile e
// Defender o l'indicizzatore tengono aperti i file appena scritti.
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:logging/logging.dart';

import 'marker.dart';
import 'paths.dart';
import 'record.dart';
import 'redact.dart';

/// Livello da `MINESYNC_LOG_LEVEL` (nome di [Level], minuscolo o no).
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

  /// Il log avviato in questo processo, se c'è.
  static LogSystem? get current => _current;

  /// Avvia il log di [process] (es. `app`, `launcher`, `guard`, `hub`) in
  /// [dir] (predefinita: [logDir] di [env]) e collega `Logger.root`. Non
  /// lancia mai: se il file non si apre resta il buffer in memoria (e
  /// [mirror]). [mirror] riceve ogni riga leggibile (es. stderr).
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
    // un secondo avvio nello stesso processo stacca il precedente senza
    // segnare l'uscita come pulita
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

  /// Id breve di questa esecuzione (6 cifre esadecimali), in ogni record.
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

  /// Ultime righe scritte (JSON), anche se il file non si è aperto.
  final _recent = <String>[];
  static const _recentMax = 1000;

  /// Ultimo errore aperto il file o in scrittura (mostrato in Diagnostica).
  Object? fileError;

  String get path => joinPath(dir, '$process.log');
  String rotated(int i) => joinPath(dir, '$process.$i.log');

  /// Le ultime [n] righe di questo processo, dal buffer in memoria.
  List<LogLine> recent([int n = 200]) {
    final from = _recent.length > n ? _recent.length - n : 0;
    return [for (final l in _recent.sublist(from)) ?LogLine.tryParse(l)];
  }

  /// Marker di questa esecuzione: dice al prossimo avvio se si è chiusa
  /// male. Restituisce la chiusura non pulita precedente, se c'è stata.
  UncleanExit? beginSession({String? version}) {
    final m = SessionMarker(dir, process);
    _marker = m;
    return m.begin(version: version, session: session);
  }

  void _open({required int rotateAbove}) {
    try {
      Directory(dir).createSync(recursive: true);
      final f = File(path);
      // una sessione nuova parte da un file quasi vuoto, come il latest.log
      // dei launcher di Minecraft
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

  /// Rinomina sostituendo; su Windows riprova se un altro processo tiene
  /// il file (antivirus, indicizzatore).
  static void _renameRetry(String from, String to) {
    for (var attempt = 0; ; attempt++) {
      try {
        final t = File(to);
        if (Platform.isWindows && t.existsSync()) t.deleteSync();
        File(from).renameSync(to);
        return;
      } on FileSystemException {
        if (attempt >= 4) return; // si continua sul file vecchio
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

  /// Chiude il file e segna l'uscita come pulita. Da chiamare prima di
  /// uscire (anche con exit()).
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
      // già chiuso
    }
    _raf = null;
    if (identical(_current, this)) _current = null;
  }
}
