// Client calls (events, port probe, cleanup) against the fake hub: paths,
// queries, bodies and response decoding.
import 'package:ms_core/ms_core.dart';
import 'package:ms_core/testing/fake_hub.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:test/test.dart';

void main() {
  late FakeHub hub;
  late HubClient client;

  setUp(() async {
    hub = await FakeHub.start();
    client = HubClient(hub.uri, idleTimeout: const Duration(seconds: 2));
  });

  tearDown(() async {
    client.close(force: true);
    await hub.close();
  });

  Map<String, Object?> ev(int seq, String type) => {
    'seq': seq,
    'ts': seq * 1000,
    'type': type,
    'space': 'survival',
  };

  test('events: pages backwards with before, filters by space and types', () async {
    hub.stubs['GET events'] = (q, _) => {
      'events': [ev(41, 'push'), ev(40, 'lock')],
      'last': 90,
      'oldest': 3,
      'more': true,
    };
    final p = await client.eventsBefore(
      42,
      limit: 2,
      space: 'survival',
      types: const [EventType.push, EventType.lock],
    );
    expect(hub.stubbed.single.query, {
      'before': '42',
      'limit': '2',
      'space': 'survival',
      'types': 'push,lock',
    });
    expect([for (final e in p.events) e.seq], [41, 40]);
    expect(p.more, isTrue);
    expect(p.oldest, 3);
    expect(p.last, 90);

    hub.stubbed.clear();
    expect(await client.events(after: 7), hasLength(2));
    expect(hub.stubbed.single.query, {'after': '7'});
  });

  test('B-PORT port probe: response and hub refusals', () async {
    hub.stubs['POST spaces/survival/lock/port-check'] = (_, _) => {
      'state': 'pending',
      'port': 25565,
    };
    final c = await client.portCheck('survival');
    expect(c.state, PortState.pending);
    expect(c.port, 25565);
    hub.stubs['POST spaces/survival/lock/port-check'] = (_, _) =>
        throw const ApiError(ErrorCode.rateLimited, 'too soon');
    await expectLater(
      client.portCheck('survival'),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', ErrorCode.rateLimited)),
    );
  });

  test('B-GC-08 cleanup: preview and cleanup, global and per space', () async {
    final preview = {
      'keep': 20,
      'spaces': [
        {'id': 'survival', 'name': 'Survival', 'now': 132, 'after': 20, 'bytes': 5 << 30},
      ],
      'now': 132,
      'after': 20,
      'bytes': 5 << 30,
    };
    hub.stubs['POST gc/preview'] = (_, _) => preview;
    hub.stubs['POST spaces/survival/gc/preview'] = (_, _) => preview;
    hub.stubs['POST gc'] = (_, _) => {'generations': 112, 'blobs': 900, 'bytes': 5 << 30};
    hub.stubs['POST spaces/survival/gc'] = (_, _) => {'generations': 1, 'blobs': 2, 'bytes': 3};

    final p = await client.gcPreview(keep: 20);
    expect(p.keep, 20);
    expect(p.spaces.single.after, 20);
    expect(p.bytes, 5 << 30);
    await client.gcPreview(
      space: 'survival',
      history: const HistorySettings(keepLast: 5, keepHours: 1, keepDays: 2),
    );
    final r = await client.gc(keep: 20);
    expect(r.generations, 112);
    expect((await client.gc(space: 'survival')).bytes, 3);
    expect(
      [for (final s in hub.stubbed) s.body],
      [
        {'keep': 20},
        {
          'history': {'keepLast': 5, 'keepHours': 1, 'keepDays': 2},
        },
        {'keep': 20},
        <String, Object?>{},
      ],
    );
  });
}
