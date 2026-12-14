// Id della richiesta (X-Request-Id): l'hub tiene quello del client se
// valido, altrimenti ne sceglie uno; lo rimanda sempre e lo mette nel corpo
// degli errori, così un errore incollato da un amico si ritrova nei log.
import 'package:ms_protocol/ms_protocol.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestHub t;
  setUp(() async => t = await TestHub.start());
  tearDown(() => t.close());

  test('quello del client torna nell\'header e nell\'errore', () async {
    final r = await t.req('GET', '/nope', headers: {requestIdHeader: 'abcdef0123456789'});
    expect(r.status, 404);
    expect(r.headers.value(requestIdHeader), 'abcdef0123456789');
    expect((r.obj['error']! as Map)['rid'], 'abcdef0123456789');
    expect(ApiError.fromJson(r.json, status: r.status).requestId, 'abcdef0123456789');
  });

  test('senza id, o con uno non valido, l\'hub ne sceglie uno', () async {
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
