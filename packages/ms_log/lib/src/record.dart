// A record on disk: one JSON line (JSON Lines). It is easy to read, it
// merges across processes by sorting on time, and a line truncated by a
// crash does not ruin the others. For people it is shown as text
// ("09:31:02.123 SEVERE sync.push  Push fallito [rid=7f3e9c01]").
import 'dart:async';
import 'dart:convert';

import 'package:logging/logging.dart';

/// Zone key holding the id of the current request (hub: every record of the
/// request carries it without it being passed by hand).
const requestIdKey = #msLogRequestId;

/// Id of the request in the current zone, if any.
String? get currentRequestId => Zone.current[requestIdKey] as String?;

/// A record read from a log file.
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

  /// Invalid line: null.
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

  /// Readable text, with local time and the stack below (indented).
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

/// JSON line of [r] for the process [process]; [redact] applies to the
/// message, error and stack.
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
