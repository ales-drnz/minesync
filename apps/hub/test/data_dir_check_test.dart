import 'dart:io';

import 'package:minesync_hub/minesync_hub.dart';
import 'package:test/test.dart';

void main() {
  test('writable data folder: no problem, no file left behind', () {
    final d = Directory.systemTemp.createTempSync('ms-data');
    addTearDown(() => d.deleteSync(recursive: true));
    expect(dataDirProblem('${d.path}/nuova'), isNull);
    expect(Directory('${d.path}/nuova').listSync(), isEmpty);
  });

  test(
    'unwritable folder: message with user and command',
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
        ? 'chmod does not apply on Windows or as root'
        : false,
  );
}
