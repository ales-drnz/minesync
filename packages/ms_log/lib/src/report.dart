// Ciò che esce dal PC: «Copia dettagli» (testo da incollare in chat) e il
// pacchetto .zip di diagnostica. Tutto passa di nuovo dalla redazione.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';

import 'paths.dart';
import 'record.dart';
import 'redact.dart';

/// Id breve di un errore mostrato all'utente (8 cifre esadecimali): lo
/// stesso finisce nel log, così dal messaggio incollato si ritrova la riga.
String newErrorId() {
  final r = Random.secure();
  return List.generate(4, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Processi i cui log finiscono in «Copia» e nel pacchetto.
const logProcesses = ['app', 'launcher', 'guard'];

/// Le ultime [max] righe dei log di [processes] in [dir], in ordine di tempo
/// (la coda del file corrente e del primo ruotato di ciascuno).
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

/// Le righe degli ultimi [bytes] di [f]; un file in uso o assente non ne ha.
List<String> _tailLines(File f, int bytes) {
  try {
    if (!f.existsSync()) return const [];
    final raf = f.openSync();
    try {
      final len = raf.lengthSync();
      final from = len > bytes ? len - bytes : 0;
      raf.setPositionSync(from);
      final data = raf.readSync(len - from);
      // ogni riga si decodifica da sola: un byte rovinato non toglie le altre
      final lines = <String>[];
      var start = 0;
      for (var i = 0; i <= data.length; i++) {
        if (i < data.length && data[i] != 0x0a) continue;
        if (i > start) lines.add(utf8.decode(data.sublist(start, i), allowMalformed: true));
        start = i + 1;
      }
      // la prima riga della coda è probabilmente tagliata a metà
      if (from > 0 && lines.isNotEmpty) lines.removeAt(0);
      return lines;
    } finally {
      raf.closeSync();
    }
  } on FileSystemException {
    return const [];
  }
}

/// Intestazione di diagnostica: righe «chiave: valore».
String headerText(Map<String, String> header) =>
    [for (final MapEntry(:key, :value) in header.entries) '$key: $value'].join('\n');

/// Testo per «Copia dettagli» di un errore (o della diagnostica, senza
/// [error]): intestazione, errore con lo stack, ultime righe del log, in un
/// blocco ``` che si incolla bene su Telegram e Discord.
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

/// Scrive in [out] il pacchetto di diagnostica: `diagnostica.txt`
/// (intestazione e ultime 500 righe leggibili), i log JSON di [dir] e i
/// file [extra] (es. `launcher.log` dell'installazione), tutti redatti.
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
        // in uso: si salta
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
      // si salta
    }
  }
  final bytes = ZipEncoder().encode(zip);
  final f = File(out);
  await f.parent.create(recursive: true);
  await f.writeAsBytes(bytes, flush: true);
  return f;
}
