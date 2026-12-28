import 'dart:convert';
import 'dart:io';

import 'package:minesync_guard/src/guard_log.dart';
import 'package:ms_log/ms_log.dart' show readRecent;
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('ms_guard_log'));
  tearDown(() => tmp.deleteSync(recursive: true));

  List<int> msg(Map<String, Object?> m) => utf8.encode('${jsonEncode(m)}\n');
  final diag = msg({'t': 'diag', 'm': 'grace period expired: killing the tree'});

  test('read with the logs of the app, without the console; the folder is created', () {
    final dir = '${tmp.path}/logs';
    GuardLog('$dir/guard.log')
      ..add([
        ...msg({'t': 'o', 'l': '<alice> hello', 'ts': 1}),
        ...diag,
        ...msg({'t': 'ack', 'id': 1}),
      ])
      ..add(msg({'t': 'exit', 'code': null, 'reason': 'killed', 'trigger': 'app', 'gaveUp': true}));
    expect(
      [for (final l in readRecent(dir)) '${l.process} ${l.message}'],
      [
        'guard grace period expired: killing the tree',
        'guard server ended: killed, code null, trigger app, processes left',
      ],
    );
  });

  test('a file grown too large starts over', () {
    final f = File('${tmp.path}/guard.log')..writeAsStringSync('x' * 100);
    GuardLog(f.path, maxBytes: 50).add(diag);
    expect(f.readAsLinesSync(), hasLength(1));
  });

  test('a file that cannot be written stops nothing', () {
    File('${tmp.path}/busy').writeAsStringSync('');
    GuardLog('${tmp.path}/busy/guard.log').add(diag);
  });
}
