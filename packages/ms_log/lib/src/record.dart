// Un record su disco: una riga JSON (JSON Lines). Si legge facilmente, si
// unisce fra processi ordinando per tempo e una riga troncata da un crash
// non rovina le altre. Per le persone si mostra come testo
// («09:31:02.123 SEVERE sync.push  Push fallito [rid=7f3e9c01]»).
import 'dart:async';
import 'dart:convert';

import 'package:logging/logging.dart';

/// Chiave di zona con l'id della richiesta in corso (hub: ogni record della
/// richiesta lo porta senza passarlo a mano).
const requestIdKey = #msLogRequestId;

/// Id della richiesta della zona corrente, se c'è.
String? get currentRequestId => Zone.current[requestIdKey] as String?;

/// Un record letto da un file di log.
final class LogLine {
  const LogLine({
    required this.time,
    required this.level,
    required this.logger,
    required this.message,
    this.process = '',
    this.error,
    this.stack,
    this.requestId,
    this.code,
  });

  final DateTime time;
  final String level;
  final String logger;
  final String message;
  final String process;
  final String? error;
  final String? stack;
  final String? requestId;
  final String? code;

  /// Riga non valida: null.
  static LogLine? tryParse(String line) {
    if (line.isEmpty || line[0] != '{') return null;
    try {
      final j = jsonDecode(line);
      if (j is! Map<String, Object?>) return null;
      final t = DateTime.tryParse(j['t'] as String? ?? '');
      if (t == null) return null;
      return LogLine(
        time: t,
        level: j['l'] as String? ?? 'INFO',
        logger: j['n'] as String? ?? '',
        message: j['m'] as String? ?? '',
        process: j['p'] as String? ?? '',
        error: j['e'] as String?,
        stack: j['st'] as String?,
        requestId: j['rid'] as String?,
        code: j['code'] as String?,
      );
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  bool get isError => level == 'SEVERE' || level == 'SHOUT';

  /// Testo leggibile, con l'ora locale e lo stack sotto (rientrato).
  String human({bool withStack = true}) {
    final l = time.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final ms = l.millisecond.toString().padLeft(3, '0');
    final day = '${l.year}-${two(l.month)}-${two(l.day)}';
    final tags = [?code, if (requestId != null) 'rid=$requestId'];
    final b = StringBuffer(
      '$day ${two(l.hour)}:${two(l.minute)}:${two(l.second)}.$ms '
      '${level.padRight(7)} ${process.isEmpty ? '' : '$process/'}$logger  $message',
    );
    if (tags.isNotEmpty) b.write(' [${tags.join(' ')}]');
    if (error != null && error != message) b.write('\n    $error');
    if (withStack && stack != null && stack!.trim().isNotEmpty) {
      for (final s in stack!.trimRight().split('\n').take(30)) {
        b.write('\n    $s');
      }
    }
    return b.toString();
  }
}

/// Riga JSON di [r] per il processo [process]; [redact] si applica a
/// messaggio, errore e stack.
String encodeRecord(
  LogRecord r, {
  required String process,
  required int pid,
  required String session,
  String Function(String)? redact,
}) {
  final red = redact ?? (String s) => s;
  final obj = r.object;
  final rid = r.zone?[requestIdKey] as String?;
  final code = obj is Map ? obj['code'] : null;
  return jsonEncode({
    't': r.time.toUtc().toIso8601String(),
    'l': r.level.name,
    'p': process,
    'pid': pid,
    's': session,
    'n': r.loggerName,
    'm': red(r.message),
    'rid': ?rid,
    if (code is String) 'code': code,
    if (r.error != null) 'e': red('${r.error}'),
    if (r.stackTrace != null) 'st': red('${r.stackTrace}'),
  });
}
