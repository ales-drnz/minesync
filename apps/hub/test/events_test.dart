// EventLog on its own: reload after a restart, damaged files, seq that
// never goes backwards.
import 'dart:io';

import 'package:minesync_hub/minesync_hub.dart';
import 'package:minesync_hub/testing/fake_clock.dart';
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

  test('seq never goes backwards after a restart, even if events were lost', () async {
    var log = await open();
    for (var i = 0; i < 5; i++) {
      log.publish('e');
    }
    final last = log.lastSeq;
    await log.close();
    // the last events never reached the disk (crash, full disk): only the
    // first line is left
    final f = segments().single;
    f.writeAsStringSync('${f.readAsLinesSync().first}\n');

    log = await open();
    final e = log.publish('after');
    expect(e.seq, greaterThan(last));
    await log.close();
  });

  test('seq goes on from the stored mark across many restarts', () async {
    var prev = 0;
    for (var round = 0; round < 3; round++) {
      final log = await open();
      final e = log.publish('e');
      expect(e.seq, greaterThan(prev));
      prev = e.seq;
      await log.close();
      // lose every event: only the stored mark is left
      for (final f in segments()) {
        f.deleteSync();
      }
    }
  });

  test('the mark is renewed as events go by', () async {
    var log = EventLog(dir.path, clock: clock, seqReserve: 4);
    await log.open();
    for (var i = 0; i < 50; i++) {
      log.publish('e');
      // before() queues behind the pending mark write
      await log.before(0, limit: 0);
    }
    final last = log.lastSeq;
    await log.close();
    for (final f in segments()) {
      f.deleteSync();
    }
    log = EventLog(dir.path, clock: clock, seqReserve: 4);
    await log.open();
    expect(log.publish('after').seq, greaterThan(last));
    await log.close();
  });

  test('a damaged seq mark falls back to the events on disk', () async {
    var log = await open();
    log.publish('a');
    log.publish('b');
    await log.close();
    for (final f in dir.listSync().whereType<File>()) {
      if (!f.path.endsWith('.jsonl')) f.writeAsStringSync('not a number');
    }
    log = await open();
    expect(log.publish('c').seq, greaterThan(2));
    expect(log.after(0), hasLength(3));
    await log.close();
  });
}
