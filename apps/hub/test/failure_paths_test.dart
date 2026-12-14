// Errori di I/O e corse sui percorsi di lock, commit e spazi: lo stato in
// memoria resta coerente con quello su disco e l'hub non cade (regole LOCK,
// PUSH, SPACE).
import 'dart:async';
import 'dart:io';

import 'package:minesync_hub/minesync_hub.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestHub t;
  late String space;

  setUp(() async {
    t = await TestHub.start();
    space = await t.createSpace('World A');
  });
  tearDown(() => t.close());

  /// Mette una cartella non vuota al posto di [path]: il rename atomico di
  /// un file su quel percorso fallisce.
  void obstruct(String path) {
    final f = File(path);
    if (f.existsSync()) f.deleteSync();
    Directory('$path/x').createSync(recursive: true);
  }

  void clear(String path) => Directory(path).deleteSync(recursive: true);

  group('LOCK', () {
    test(
      'lock.json non scrivibile quando il lock scade: l\'hub registra l\'errore e non cade',
      () async {
        await t.lock(space);
        obstruct('${t.data}/spaces/$space/lock.json');
        t.clock.advance(const Duration(seconds: 91));
        final errors = <Object>[];
        await runZonedGuarded(() async {
          t.store.checkStaleLocks();
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }, (e, _) => errors.add(e));
        expect(errors, isEmpty);
        expect(t.logs.any((l) => l.contains('lock.json')), isTrue);
        expect(t.hub.events.after(0).last.type, 'stale');
        clear('${t.data}/spaces/$space/lock.json');
      },
    );

    test('lock.json non scrivibile alla presa: errore e nessun lock orfano in memoria', () async {
      obstruct('${t.data}/spaces/$space/lock.json');
      await expectLater(
        t.store.acquire(
          alice,
          admin: false,
          id: space,
          info: const LockInfo(action: 'play'),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(t.store.lockSnapshot(space), isNull);
      expect(t.hub.events.after(0).where((e) => e.type == 'lock'), isEmpty);
      clear('${t.data}/spaces/$space/lock.json');
      // nessuno resta bloccato da una presa mai riuscita
      expect((await t.lock(space, as: 'bob')).length, 64);
    });

    test('B-LOCK-11 un heartbeat superato da una presa forzata riceve lock_lost', () async {
      final (g, _) = await t.store.acquire(
        alice,
        admin: false,
        id: space,
        info: const LockInfo(action: 'play'),
      );
      final changes = <LockChange>[];
      t.store.lockListeners.add(changes.add);
      // il cambio di giocatori fa scrivere lock.json: la presa arriva durante l'attesa
      final beat = t.store.heartbeat(
        alice,
        space,
        g.token,
        const LockInfo(action: 'play', players: ['alex']),
      );
      final taken = t.store.acquire(
        bob,
        admin: true,
        id: space,
        info: const LockInfo(action: 'play'),
        force: true,
      );
      await expectLater(
        beat,
        throwsA(isA<ApiError>().having((e) => e.code, 'code', ErrorCode.lockLost)),
      );
      await taken;
      expect(changes.map((c) => (c.kind, c.holder.name)), [
        (LockChangeKind.forced, 'alice'),
        (LockChangeKind.acquired, 'bob'),
      ]);
      expect(t.store.lockSnapshot(space)!.name, 'bob');
    });

    test('B-LOCK-11 space_gone anche dopo un riavvio dell\'hub; l\'id non viene riusato', () async {
      final tok = await t.lock(space);
      t.clock.advance(const Duration(seconds: 100));
      expect((await t.req('DELETE', '/spaces/$space', as: 'carol')).status, 200);
      await t.restart();
      final r = await t.req('POST', '/spaces/$space/lock/heartbeat', body: {'token': tok});
      expect(r.status, 404);
      expect(r.code, 'space_gone');
      expect(await t.createSpace('World A'), 'world-a-2');
    });
  });

  group('PUSH', () {
    test(
      'le sessioni di push, che contengono il token del lock, sono scritte con mode 0600',
      () async {
        expect((await t.push(space, {'a.txt': bytes('a')})).status, 200);
        final f = '${t.data}/pushes/${t.lastPush}.json';
        expect(FileStat.statSync(f).mode & 0x1ff, 0x180);
        expect(FileStat.statSync('${t.data}/spaces/$space/lock.json').mode & 0x1ff, 0x180);
      },
    );

    test(
      'pushes/<id>.json non scrivibile dopo il commit: generazione restituita ed evento push',
      () async {
        final tok = await t.lock(space);
        final h = await t.head(space);
        final files = {'a.txt': bytes('a')};
        final b = await t.req(
          'POST',
          '/spaces/$space/pushes',
          body: PushBegin(
            parent: h.n,
            parentDigest: h.digest,
            lockToken: tok,
            manifest: manifestOf(files),
          ).toJson(),
        );
        expect(b.status, 201);
        final id = b.obj['pushId']! as String;
        for (final hh in (b.obj['missing']! as List<Object?>).cast<String>()) {
          expect((await t.req('PUT', '/pushes/$id/blobs/$hh', raw: files['a.txt'])).status, 201);
        }
        obstruct('${t.data}/pushes/$id.json');
        final c = await t.req('POST', '/pushes/$id/commit');
        expect(c.status, 200, reason: '$c');
        expect((await t.head(space)).n, h.n + 1);
        expect(t.hub.events.after(0).where((e) => e.type == 'push'), hasLength(1));
        expect(t.logs.any((l) => l.contains(id)), isTrue);
        // il nuovo tentativo è un replay e non ripubblica l'evento
        final again = await t.req('POST', '/pushes/$id/commit');
        expect(again.status, 200);
        expect(t.hub.events.after(0).where((e) => e.type == 'push'), hasLength(1));
        clear('${t.data}/pushes/$id.json');
      },
    );
  });

  group('DISCO', () {
    test('H1 members.json non scrivibile: niente errore non gestito, si riprova', () async {
      final path = '${t.data}/members-h1.json';
      final logs = <String>[];
      final m = Members(path, clock: t.clock, log: logs.add);
      obstruct(path);
      final errors = <Object>[];
      await runZonedGuarded(() async {
        m.seen(alice);
        await m.flush();
      }, (e, _) => errors.add(e));
      expect(errors, isEmpty);
      expect(logs.single, contains('members.json non salvato'));
      // setRole riferisce l'errore a chi ha chiesto il cambio
      await expectLater(
        m.setRole(bob.id, bob.name, Role.admin),
        throwsA(isA<FileSystemException>()),
      );
      clear(path);
      await m.setRole(bob.id, bob.name, Role.admin);
      expect(File(path).readAsStringSync(), allOf(contains(alice.id), contains(bob.id)));
      expect(logs.last, contains('di nuovo salvato'));
    });

    test('H2 un upload fermo libera il suo posto dopo uploadIdle', () async {
      await t.close();
      t = await TestHub.start(
        options: const StoreOptions(
          maintenanceDelay: Duration(days: 1),
          uploadIdle: Duration(milliseconds: 200),
        ),
      );
      space = await t.createSpace('World A');
      final tok = await t.lock(space);
      final h = await t.head(space);
      final files = {'a.txt': bytes('abcdef')};
      final b = await t.req(
        'POST',
        '/spaces/$space/pushes',
        body: PushBegin(
          parent: h.n,
          parentDigest: h.digest,
          lockToken: tok,
          manifest: manifestOf(files),
        ).toJson(),
      );
      final id = b.obj['pushId']! as String;
      final hash = (b.obj['missing']! as List<Object?>).single! as String;
      // il client manda un pezzo e poi tace (portatile in sospensione)
      final body = StreamController<List<int>>()..add(bytes('abc'));
      final up = t.store.upload(alice, id, hash, body.stream, contentLength: 6);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(t.store.blobs.uploads.active, 1);
      await expectLater(up, throwsA(isA<ApiError>()));
      expect(t.store.blobs.uploads.active, 0);
      expect(t.logs.any((l) => l.contains('fermo')), isTrue);
      unawaited(body.close());
      // lo stesso blob si carica di nuovo senza problemi
      expect((await t.req('PUT', '/pushes/$id/blobs/$hash', raw: files['a.txt'])).status, 201);
    });
  });

  group('SPACE', () {
    test('creazione fallita dopo space.json: lo spazio non ricompare al riavvio', () async {
      obstruct('${t.data}/spaces/survival/head.json');
      final r = await t.req(
        'POST',
        '/spaces',
        as: 'carol',
        body: {'name': 'Survival', 'profile': 'minecraft'},
      );
      expect(r.status, 500);
      expect(t.store.spaceIds, isNot(contains('survival')));
      clear('${t.data}/spaces/survival/head.json');
      await t.restart();
      expect(t.store.spaceIds, isNot(contains('survival')));
      expect(t.store.spaceIds, contains(space));
    });
  });
}
