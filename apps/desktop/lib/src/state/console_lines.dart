// Lines of the server console and what they mean.

import 'package:flutter/foundation.dart';
import 'package:ms_session/ms_session.dart';

/// Console line kind, as the interface colours it.
enum ConsoleKind { info, dim, warn, err, join, ok, cmd }

/// MineSync messages in the console, translated by the screen.
enum ConsoleNote { starting, ready, autosaved, uploaded, crashed, stopping }

/// A console line: from the server ([text]) or from MineSync ([note]).
@immutable
final class ConsoleEntry {
  const ConsoleEntry({
    required this.at,
    required this.kind,
    required this.level,
    this.text = '',
    this.note,
    this.args = const [],
  });

  final DateTime at;
  final ConsoleKind kind;

  /// Level column: INFO, WARN, ERR, JOIN, CMD, MS.
  final String level;
  final String text;
  final ConsoleNote? note;
  final List<Object?> args;

  bool get isWarnOrErr => kind == ConsoleKind.warn || kind == ConsoleKind.err;
}

final _lineRe = RegExp(
  r'^\[(?:\d\d:){2}\d\d\] \[[^\]]*/(INFO|WARN|WARNING|ERROR|FATAL|DEBUG)\](?: \[[^\]]*\])?: ?(.*)$',
);

final _joinRe = RegExp(r'^\.?\w+ (joined|left) the game$');

/// Server line → console line (level and colour from the log).
ConsoleEntry classifyLine(ServerLine l) {
  final m = _lineRe.firstMatch(l.text);
  if (m == null) {
    return ConsoleEntry(
      at: l.at,
      kind: l.stderr ? ConsoleKind.err : ConsoleKind.info,
      level: l.stderr ? 'ERR' : '',
      text: l.text,
    );
  }
  final body = m[2]!;
  final (kind, level) = switch (m[1]) {
    'WARN' || 'WARNING' => (ConsoleKind.warn, 'WARN'),
    'ERROR' || 'FATAL' => (ConsoleKind.err, 'ERR'),
    'DEBUG' => (ConsoleKind.dim, 'DEBUG'),
    _ when _joinRe.hasMatch(body) => (ConsoleKind.join, 'JOIN'),
    _ => (ConsoleKind.info, 'INFO'),
  };
  return ConsoleEntry(at: l.at, kind: kind, level: level, text: body);
}

/// The lines to show in the crash dialog: the last error lines without
/// duplicates and Fabric's explanations about incompatible mods («- Mod 'X'
/// requires …»), which the server does not write as errors; at most 5, in
/// order.
List<String> crashLines(Iterable<ConsoleEntry> console) {
  final why = RegExp(r"^\s*- Mod '");
  final out = <String>[];
  for (final l in console.toList().reversed) {
    if (l.kind != ConsoleKind.err && !why.hasMatch(l.text)) continue;
    final t = l.text.trim();
    if (out.contains(t)) continue;
    out.add(t);
    if (out.length == 5) break;
  }
  return out.reversed.toList();
}
