// What client and hub web both read of `GET /events`.
import 'package:ms_protocol/shared.dart';
import 'package:test/test.dart';

void main() {
  Map<String, Object?> ev(int seq) => {'seq': seq, 'ts': seq * 1000, 'type': 'push'};

  test('EventPage: a page backwards, in the order of the hub', () {
    final p = EventPage.fromJson({
      'events': [ev(41), ev(40)],
      'last': 90,
      'oldest': 3,
      'more': true,
    });
    expect([for (final e in p.events) e.seq], [41, 40]);
    expect((p.last, p.oldest, p.more), (90, 3, true));
  });

  test('EventPage: what a hub does not send is taken as nothing more', () {
    final p = EventPage.fromJson({'events': <Object?>[]});
    expect((p.last, p.oldest, p.more), (0, null, false));
    expect(() => EventPage.fromJson({'last': 1}), throwsFormatException);
  });
}
