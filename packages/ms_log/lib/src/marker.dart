// Unclean shutdowns without Crashpad: at startup `<process>.session` (pid,
// version, time) is written and deleted on a clean exit. If it already
// exists at startup, the previous run ended badly (native crash, killed
// process, power loss): the app says so and offers to copy the details.
import 'dart:convert';
import 'dart:io';

import 'paths.dart';

/// The previous run, which did not close cleanly.
final class UncleanExit {
  const UncleanExit({this.pid, this.version, this.startedAt, this.session});

  final int? pid;
  final String? version;
  final DateTime? startedAt;

  /// Session id of its log records (to find them again).
  final String? session;

  @override
  String toString() =>
      'chiusura non pulita: pid ${pid ?? '?'}, versione ${version ?? '?'}, '
      'avviata ${startedAt?.toIso8601String() ?? '?'}, sessione ${session ?? '?'}';
}

final class SessionMarker {
  SessionMarker(this.dir, this.process);

  final String dir;
  final String process;

  String get path => joinPath(dir, '$process.session');

  /// Writes the marker; returns the one left behind by a previous run that
  /// did not close cleanly.
  UncleanExit? begin({String? version, String? session}) {
    final f = File(path);
    UncleanExit? prev;
    try {
      if (f.existsSync()) {
        final j = jsonDecode(f.readAsStringSync());
        prev = j is Map<String, Object?>
            ? UncleanExit(
                pid: j['pid'] as int?,
                version: j['v'] as String?,
                startedAt: DateTime.tryParse(j['t'] as String? ?? ''),
                session: j['s'] as String?,
              )
            : const UncleanExit();
      }
    } on Object {
      prev = const UncleanExit();
    }
    try {
      Directory(dir).createSync(recursive: true);
      f.writeAsStringSync(
        jsonEncode({
          'pid': pid,
          'v': ?version,
          's': ?session,
          't': DateTime.now().toUtc().toIso8601String(),
        }),
        flush: true,
      );
    } on FileSystemException {
      // without a marker only the warning at the next start is lost
    }
    return prev;
  }

  /// Clean exit.
  void end() {
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // already gone
    }
  }
}
