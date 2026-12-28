// The --log file: what the guard would tell the app once the app is gone.
// One JSON line per message, in the format of packages/ms_log (the guard has
// no ms_* dependency), so the diagnostics of the app show them among its own.
// The console is left out: the server keeps it in its own logs folder.
import 'dart:convert';
import 'dart:io';

import 'protocol.dart';

final class GuardLog {
  GuardLog(this.path, {this.maxBytes = 1 << 20});

  final String path;

  /// A file larger than this starts over.
  final int maxBytes;

  /// Appends the messages in [bytes] (whole protocol lines). Never throws: the
  /// log is an aid, it must not stop anything.
  void add(List<int> bytes) {
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      final out = StringBuffer();
      for (final line in const LineSplitter().convert(utf8.decode(bytes, allowMalformed: true))) {
        final text = describeGuardMsg(jsonDecode(line));
        if (text == null) continue;
        out.writeln(
          jsonEncode({'t': now, 'l': 'INFO', 'p': 'guard', 'pid': pid, 'n': 'guard', 'm': text}),
        );
      }
      if (out.isEmpty) return;
      final f = File(path)..parent.createSync(recursive: true);
      final fresh = f.existsSync() && f.lengthSync() > maxBytes;
      f.writeAsStringSync('$out', mode: fresh ? FileMode.write : FileMode.append, flush: true);
    } on Object {
      // see above
    }
  }
}

/// A message of the guard in plain words, for a log; null for the console and
/// for the outcomes of commands.
String? describeGuardMsg(Object? m) {
  if (m is! Map) return null;
  return switch (m['t']) {
    GuardMsg.started => 'server started: pid ${m['pid']}, containment ${jsonEncode(m['contain'])}',
    GuardMsg.state => 'stopping (${m['trigger']})',
    GuardMsg.diag => '${m['m']}',
    GuardMsg.exit => [
      'server ended: ${m['reason']}, code ${m['code']}',
      if (m['trigger'] != null) 'trigger ${m['trigger']}',
      if (m['forced'] == true) 'forced',
      if (m['gaveUp'] == true) 'processes left',
      if (m['message'] != null) '${m['message']}',
    ].join(', '),
    _ => null,
  };
}
