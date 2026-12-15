// What leaves the PC: «Copy details» (text to paste in a chat) and the
// diagnostics .zip bundle. Everything goes through redaction again.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';

import 'paths.dart';
import 'record.dart';
import 'redact.dart';

/// Short id of an error shown to the user (8 hex digits): the same one goes
/// into the log, so the line can be found from the pasted message.
String newErrorId() {
  final r = Random.secure();
  return List.generate(4, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Processes whose logs end up in «Copy details» and in the bundle.
const logProcesses = ['app', 'launcher', 'guard'];

/// The last [max] lines of the logs of [processes] in [dir], in time order
/// (the tail of the current file and of the first rotated one of each).
List<LogLine> readRecent(String dir, {List<String> processes = logProcesses, int max = 200}) {
  final out = <LogLine>[];
  for (final p in processes) {
    for (final name in ['$p.1.log', '$p.log']) {
      for (final l in _tailLines(File(joinPath(dir, name)), 512 << 10)) {
        final r = LogLine.tryParse(l);
        if (r != null) out.add(r);
      }
    }
  }
  out.sort((a, b) => a.time.compareTo(b.time));
  return out.length > max ? out.sublist(out.length - max) : out;
}

/// The lines in the last [bytes] of [f]; a file in use or missing has none.
List<String> _tailLines(File f, int bytes) {
  try {
    if (!f.existsSync()) return const [];
    final raf = f.openSync();
    try {
      final len = raf.lengthSync();
      final from = len > bytes ? len - bytes : 0;
      raf.setPositionSync(from);
      final data = raf.readSync(len - from);
      // each line is decoded on its own: a damaged byte does not drop the rest
      final lines = <String>[];
      var start = 0;
      for (var i = 0; i <= data.length; i++) {
        if (i < data.length && data[i] != 0x0a) continue;
        if (i > start) lines.add(utf8.decode(data.sublist(start, i), allowMalformed: true));
        start = i + 1;
      }
      // the first line of the tail is probably cut in half
      if (from > 0 && lines.isNotEmpty) lines.removeAt(0);
      return lines;
    } finally {
      raf.closeSync();
    }
  } on FileSystemException {
    return const [];
  }
}

/// Diagnostics header: "key: value" lines.
String headerText(Map<String, String> header) =>
    [for (final MapEntry(:key, :value) in header.entries) '$key: $value'].join('\n');

/// Text for «Copy details» of an error (or of the diagnostics, without
/// [error]): header, error with its stack, last log lines, in a ```
/// block that pastes well into Telegram and Discord.
String detailsText({
  required Map<String, String> header,
  String? title,
  String? errorId,
  Object? error,
  StackTrace? stack,
  List<LogLine> recent = const [],
  Redactor? redactor,
}) {
  final red = redactor ?? Redactor();
  final b = StringBuffer('```\n');
  if (title != null) b.writeln(title);
  if (errorId != null) b.writeln('rif. $errorId');
  b.writeln(headerText(header));
  if (error != null) {
    b
      ..writeln()
      ..writeln('errore: $error');
    final st = stack?.toString().trimRight();
    if (st != null && st.isNotEmpty) {
      for (final l in st.split('\n').take(25)) {
        b.writeln('  $l');
      }
    }
  }
  if (recent.isNotEmpty) {
    b
      ..writeln()
      ..writeln('ultime righe del log:');
    for (final l in recent) {
      b.writeln(l.human(withStack: l.isError));
    }
  }
  b.write('```');
  return red(b.toString());
}

/// Writes the diagnostics bundle to [out]: `diagnostica.txt` (header and
/// last 500 readable lines), the JSON logs in [dir] and the [extra] files
/// (e.g. the installation's `launcher.log`), all redacted.
Future<File> exportBundle({
  required String dir,
  required Map<String, String> header,
  required String out,
  Map<String, String> extra = const {},
  Redactor? redactor,
}) async {
  final red = redactor ?? Redactor();
  final zip = Archive();
  void addText(String name, String text) {
    final bytes = utf8.encode(red(text));
    zip.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  final recent = readRecent(dir, max: 500);
  addText(
    'diagnostica.txt',
    '${headerText(header)}\n\n${[for (final l in recent) l.human()].join('\n')}\n',
  );
  final d = Directory(dir);
  if (d.existsSync()) {
    for (final e in d.listSync()) {
      if (e is! File) continue;
      final name = e.uri.pathSegments.last;
      if (!name.endsWith('.log') && !name.endsWith('.session')) continue;
      try {
        addText('log/$name', e.readAsStringSync(encoding: const Utf8Codec(allowMalformed: true)));
      } on FileSystemException {
        // in use: skipped
      }
    }
  }
  for (final MapEntry(key: name, value: path) in extra.entries) {
    try {
      final f = File(path);
      if (f.existsSync()) {
        addText(name, f.readAsStringSync(encoding: const Utf8Codec(allowMalformed: true)));
      }
    } on FileSystemException {
      // skipped
    }
  }
  final bytes = ZipEncoder().encode(zip);
  final f = File(out);
  await f.parent.create(recursive: true);
  await f.writeAsBytes(bytes, flush: true);
  return f;
}
