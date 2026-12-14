// Request id (X-Request-Id): the hub keeps the client's one if valid,
// otherwise picks one; it always sends it back and puts it in the error
// body, so an error pasted by a friend can be found in the logs.
import 'package:ms_protocol/ms_protocol.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestHub t;
  setUp(() async => t = await TestHub.start());
  tearDown(() => t.close());

  test('the client\'s one comes back in the header and in the error', () async {
    final r = await t.req('GET', '/nope', headers: {requestIdHeader: 'abcdef0123456789'});
    expect(r.status, 404);
    expect(r.headers.value(requestIdHeader), 'abcdef0123456789');
    expect((r.obj['error']! as Map)['rid'], 'abcdef0123456789');
    expect(ApiError.fromJson(r.json, status: r.status).requestId, 'abcdef0123456789');
  });

  test('with no id, or an invalid one, the hub picks one', () async {
    for (final h in [
      <String, String>{},
      {requestIdHeader: 'NON VALIDO!'},
    ]) {
      final r = await t.req('GET', '/hub', headers: h);
      expect(r.status, 200);
      expect(validRequestId(r.headers.value(requestIdHeader)), isTrue);
    }
  });
}
