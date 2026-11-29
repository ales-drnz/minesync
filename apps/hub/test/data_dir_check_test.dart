import 'dart:io';

import 'package:minesync_hub/minesync_hub.dart';
import 'package:test/test.dart';

void main() {
  test('cartella dei dati scrivibile: nessun problema, nessun file lasciato', () {
    final d = Directory.systemTemp.createTempSync('ms-data');
    addTearDown(() => d.deleteSync(recursive: true));
    expect(dataDirProblem('${d.path}/nuova'), isNull);
    expect(Directory('${d.path}/nuova').listSync(), isEmpty);
  });

  test(
    'cartella non scrivibile: messaggio con utente e comando',
    () {
      final d = Directory.systemTemp.createTempSync('ms-data');
      addTearDown(() {
        Process.runSync('chmod', ['755', d.path]);
        d.deleteSync(recursive: true);
      });
      Process.runSync('chmod', ['555', d.path]);
      final m = dataDirProblem(d.path, uid: '65532', gid: '65532');
      expect(m, contains(d.path));
      expect(m, contains('65532:65532'));
      expect(m, contains('sudo chown -R 65532:65532'));
    },
    skip: Platform.isWindows || Process.runSync('id', ['-u']).stdout.toString().trim() == '0'
        ? 'chmod non vale su Windows o da root'
        : false,
  );
}
