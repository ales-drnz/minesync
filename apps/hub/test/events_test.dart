// EventLog on its own: reload after a restart, damaged files.
import 'dart:io';

import 'package:minesync_hub/minesync_hub.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  final clock = FakeClock();

  setUp(() async => dir = await Directory.systemTemp.createTemp('minesync-events-test-'));
  tearDown(() => dir.delete(recursive: true));

  Future<EventLog> open() async {
    final log = EventLog(dir.path, clock: clock);
    await log.open();
    return log;
  }

  List<File> segments() =>
      dir.listSync().whereType<File>().where((f) => f.path.endsWith('.jsonl')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  test('a broken UTF-8 byte does not stop the log from opening', () async {
    var log = await open();
    log.publish('a');
    log.publish('b');
    await log.close();
    final f = segments().single;
    // a stray byte that is not valid UTF-8, in the middle of the first line
    final bytes = f.readAsBytesSync();
    bytes[5] = 0xff;
    f.writeAsBytesSync(bytes);

    log = await open();
    // the damaged line is skipped, the other one survives
    expect(log.after(0).map((e) => e.type), ['b']);
    final older = await log.before(1 << 40);
    expect(older.events.map((e) => e.type), ['b']);
    await log.close();
  });

  test('a line cut short by a crash does not swallow the next event', () async {
    var log = await open();
    log.publish('a');
    await log.close();
    final f = segments().single;
    // half of an event, with no newline: a write interrupted by a crash
    f.writeAsStringSync('{"seq":2,"ts":1,"ty', mode: FileMode.append);

    log = await open();
    log.publish('c');
    await log.close();

    log = await open();
    expect(log.after(0).map((e) => e.type), ['a', 'c']);
    await log.close();
  });
}
