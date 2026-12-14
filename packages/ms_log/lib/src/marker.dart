// Chiusure non pulite senza Crashpad: all'avvio si scrive
// `<processo>.session` (pid, versione, ora) e lo si cancella all'uscita
// pulita. Se all'avvio c'è già, l'esecuzione precedente è finita male (crash
// nativo, processo ucciso, corrente mancata): l'app lo dice e propone di
// copiare i dettagli.
import 'dart:convert';
import 'dart:io';

import 'paths.dart';

/// L'esecuzione precedente che non si è chiusa bene.
final class UncleanExit {
  const UncleanExit({this.pid, this.version, this.startedAt, this.session});

  final int? pid;
  final String? version;
  final DateTime? startedAt;

  /// Id di sessione dei suoi record nel log (per ritrovarli).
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

  /// Scrive il marker; restituisce quello lasciato da un'esecuzione
  /// precedente non chiusa bene.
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
      // senza marker si perde solo l'avviso al prossimo avvio
    }
    return prev;
  }

  /// Uscita pulita.
  void end() {
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // già sparito
    }
  }
}
