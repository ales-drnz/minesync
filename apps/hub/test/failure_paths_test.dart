// I/O errors and races on the lock, commit and space paths: the in-memory
// state stays consistent with the on-disk one and the hub does not go down
// (rules LOCK, PUSH, SPACE).
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:minesync_hub/minesync_hub.dart';
import 'package:ms_core/ms_core.dart';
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

  /// Puts a non-empty folder in place of [path]: the atomic rename of a file
  /// onto that path fails.
  void obstruct(String path) {
    final f = File(path);
    if (f.existsSync()) f.deleteSync();
    Directory('$path/x').createSync(recursive: true);
  }

  void clear(String path) => Directory(path).deleteSync(recursive: true);

  group('LOCK', () {
    test(
      'lock.json not writable when the lock expires: the hub logs the error and does not go down',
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

    test('lock.json not writable on take: error and no orphan lock in memory', () async {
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
      // nobody stays blocked by a take that never succeeded
      expect((await t.lock(space, as: 'bob')).length, 64);
    });

    test('B-LOCK-11 a heartbeat overtaken by a forced take gets lock_lost', () async {
      final (g, _) = await t.store.acquire(
        alice,
        admin: false,
        id: space,
        info: const LockInfo(action: 'play'),
      );
      final changes = <LockChange>[];
      t.store.lockListeners.add(changes.add);
      // the change of players makes lock.json be written: the take arrives
      // during the wait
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

    test('B-LOCK-11 space_gone also after a hub restart; the id is not reused', () async {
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
    test('push sessions, which contain the lock token, are written with mode 0600', () async {
      expect((await t.push(space, {'a.txt': bytes('a')})).status, 200);
      final f = '${t.data}/pushes/${t.lastPush}.json';
      expect(FileStat.statSync(f).mode & 0x1ff, 0x180);
      expect(FileStat.statSync('${t.data}/spaces/$space/lock.json').mode & 0x1ff, 0x180);
    });

    test(
      'pushes/<id>.json not writable after the commit: generation returned and push event',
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
        // the new attempt is a replay and does not republish the event
        final again = await t.req('POST', '/pushes/$id/commit');
        expect(again.status, 200);
        expect(t.hub.events.after(0).where((e) => e.type == 'push'), hasLength(1));
        clear('${t.data}/pushes/$id.json');
      },
    );
  });

  group('DISCO', () {
    test('H1 members.json not writable: no unhandled error, it retries', () async {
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
      expect(logs.single, contains('members.json not saved'));
      // setRole reports the error to whoever asked for the change
      await expectLater(
        m.setRole(bob.id, bob.name, Role.admin),
        throwsA(isA<FileSystemException>()),
      );
      clear(path);
      await m.setRole(bob.id, bob.name, Role.admin);
      expect(File(path).readAsStringSync(), allOf(contains(alice.id), contains(bob.id)));
      expect(logs.last, contains('saved again'));
    });

    test('H2 a stalled upload frees its slot after uploadIdle', () async {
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
      // the client sends a piece and then goes silent (laptop asleep)
      final body = StreamController<List<int>>()..add(bytes('abc'));
      final up = t.store.upload(alice, id, hash, body.stream, contentLength: 6);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(t.store.blobs.uploads.active, 1);
      await expectLater(up, throwsA(isA<ApiError>()));
      expect(t.store.blobs.uploads.active, 0);
      expect(t.logs.any((l) => l.contains('stalled')), isTrue);
      unawaited(body.close());
      // the same blob uploads again without problems
      expect((await t.req('PUT', '/pushes/$id/blobs/$hash', raw: files['a.txt'])).status, 201);
    });
  });

  group('H4', () {
    test('a push begin body above 16 MiB is refused before it is read', () async {
      await t.lock(space);
      expect(t.hub.config.jsonLimit, 16 << 20);
      final r = await t.req(
        'POST',
        '/spaces/$space/pushes',
        raw: List.filled((16 << 20) + 1, 0x20),
        headers: {'Content-Type': 'application/json'},
      );
      expect(r.status, 413);
      expect(r.code, 'too_large');
    });

    test('stalled push begin bodies free their slot after uploadIdle', () async {
      await t.close();
      t = await TestHub.start(
        options: const StoreOptions(
          maintenanceDelay: Duration(days: 1),
          uploadIdle: Duration(milliseconds: 300),
        ),
      );
      space = await t.createSpace('World A');
      final tok = await t.lock(space);
      final h = await t.head(space);
      // two clients start a begin body and then go silent: both slots taken
      final stalled = <Future<void>>[];
      final sockets = <Socket>[];
      for (final who in ['bob', 'carol']) {
        final so = await Socket.connect(
          InternetAddress.loopbackIPv4,
          t.hub.port,
          sourceAddress: InternetAddress(ipOf[who]!),
        );
        so.write(
          'POST /api/v1/spaces/$space/pushes HTTP/1.1\r\n'
          'Host: 127.0.0.1:${t.hub.port}\r\n'
          '$csrfHeader: 1\r\n'
          'Content-Type: application/json\r\n'
          'Content-Length: 1000\r\n\r\n'
          '{"parent":',
        );
        await so.flush();
        sockets.add(so);
        stalled.add(so.drain<void>());
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final sw = Stopwatch()..start();
      final ok = await t.req(
        'POST',
        '/spaces/$space/pushes',
        body: PushBegin(
          parent: h.n,
          parentDigest: h.digest,
          lockToken: tok,
          manifest: manifestOf({'a.txt': bytes('abc')}),
        ).toJson(),
      );
      expect(ok.status, 201);
      expect(sw.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 250)));
      // the hub gives up on them and drops the connections
      await Future.wait(stalled).timeout(const Duration(seconds: 5));
      for (final so in sockets) {
        so.destroy();
      }
    });
  });

  group('H5', () {
    test('a write that fills the volume halfway answers 507 disk_full, not 500', () async {
      // /dev/full fails every write with ENOSPC, like a volume that fills
      // up during an upload after checkDisk let it start
      t.hub.apiRoutes.add((req, who, admin, segs) async {
        if (segs.firstOrNull != 'fill') return false;
        final f = await File('/dev/full').open(mode: FileMode.writeOnly);
        try {
          await f.writeFrom(List.filled(4096, 1));
          await f.flush();
        } finally {
          await f.close();
        }
        return true;
      });
      final r = await t.req('POST', '/fill');
      expect(r.status, 507);
      expect(r.code, 'disk_full');
      expect(t.logs.last, contains('disk full'));
    }, testOn: 'linux');

    test('a push declaring a blob above chunkMax is refused at begin', () async {
      final tok = await t.lock(space);
      final r = await t.req(
        'POST',
        '/spaces/$space/pushes',
        body: PushBegin(
          parent: 0,
          parentDigest: emptyDigest,
          lockToken: tok,
          manifest: Manifest({'huge.bin': FileEntry(size: (2 << 20) + 1, h: 'a' * 64)}),
        ).toJson(),
      );
      expect(r.status, 413);
      expect(r.code, 'too_large');
      expect(r.details['path'], 'huge.bin');
      expect(t.store.blobs.uploads.active, 0);
    });
  });

  group('H9', () {
    test('fields of the wrong type answer 400, not 500', () async {
      Future<void> bad(String method, String path, Object body, {String as = 'alice'}) async {
        final r = await t.req(method, path, as: as, body: body);
        expect(r.status, 400, reason: '$method $path $body: $r');
        expect(r.code, 'bad_request');
      }

      for (final info in [
        {'client': 1},
        {'action': true},
        {'players': 'alice'},
        {
          'players': [1],
        },
        {'port': '25565'},
        {'ready': 'yes'},
        {'saves': 1.5},
      ]) {
        await bad('POST', '/spaces/$space/lock', {'info': info});
      }
      final tok = await t.lock(space);
      await bad('POST', '/spaces/$space/lock/heartbeat', {
        'token': tok,
        'info': {'address': 7},
      });
      await bad('DELETE', '/spaces/$space/lock', {'token': 42});
      final h = await t.head(space);
      final begin = PushBegin(
        parent: h.n,
        parentDigest: h.digest,
        lockToken: tok,
        manifest: manifestOf({'a.txt': bytes('x')}),
      ).toJson();
      await bad('POST', '/spaces/$space/pushes', {...begin, 'message': 3});
      await bad('POST', '/spaces/$space/restore', {
        'generation': 0,
        'message': ['x'],
      }, as: 'carol');
    });

    test('the lock port must be 1-65535', () async {
      for (final port in [0, -1, 65536]) {
        final r = await t.req(
          'POST',
          '/spaces/$space/lock',
          body: {
            'info': {'client': 'test', 'port': port},
          },
        );
        expect(r.status, 400, reason: '$port: $r');
        expect(r.details['field'], 'info.port');
      }
      final tok = await t.lock(space);
      final r = await t.req(
        'POST',
        '/spaces/$space/lock/heartbeat',
        body: {
          'token': tok,
          'info': {'port': 70000},
        },
      );
      expect(r.status, 400);
      final ok = await t.req(
        'POST',
        '/spaces/$space/lock/heartbeat',
        body: {
          'token': tok,
          'info': {'port': 25565},
        },
      );
      expect(ok.status, 200);
    });
  });

  group('H10', () {
    Future<Res> beginWith(String tok, Manifest m) async {
      final h = await t.head(space);
      return t.req(
        'POST',
        '/spaces/$space/pushes',
        body: PushBegin(parent: h.n, parentDigest: h.digest, lockToken: tok, manifest: m).toJson(),
      );
    }

    test('a present blob declared with another size counts as missing', () async {
      final abc = bytes('abc');
      final h = sha256Hex(Uint8List.fromList(abc));
      expect((await t.push(space, {'a.txt': abc})).status, 200);
      final tok = t.tokens['$space/alice'] ?? await t.lock(space);
      final b = await beginWith(tok, Manifest({'b.txt': FileEntry(size: 999, h: h)}));
      expect(b.status, 201, reason: '$b');
      expect(b.obj['missing'], [h]);
      final pid = b.obj['pushId']! as String;
      // the real bytes cannot pass for 999 bytes, and nothing commits
      final up = await t.req('PUT', '/pushes/$pid/blobs/$h', raw: abc);
      expect(up.status, 422);
      expect((await t.req('POST', '/pushes/$pid/commit')).code, 'push_incomplete');
      expect(File(t.store.blobs.pathOf(h)).readAsBytesSync(), abc);
    });

    test('a stored blob cut short is uploaded again by the next push', () async {
      final data = bytes('some content');
      final h = sha256Hex(Uint8List.fromList(data));
      expect((await t.push(space, {'a.txt': data})).status, 200);
      final f = File(t.store.blobs.pathOf(h))..writeAsBytesSync(data.sublist(0, 4));
      final tok = t.tokens['$space/alice'] ?? await t.lock(space);
      final b = await beginWith(tok, manifestOf({'a.txt': data, 'b.txt': data}));
      expect(b.obj['missing'], [h]);
      final pid = b.obj['pushId']! as String;
      expect((await t.req('PUT', '/pushes/$pid/blobs/$h', raw: data)).status, 201);
      expect(f.readAsBytesSync(), data);
      expect((await t.req('POST', '/pushes/$pid/commit')).status, 200);
    });
  });

  group('SPACE', () {
    test(
      'H8 a failure after the point of no return still answers 200 and announces the deletion',
      () async {
        // a folder the hub cannot empty: deleting the trash fails
        final stuck = Directory('${t.data}/spaces/$space/stuck')..createSync();
        File('${stuck.path}/f').writeAsStringSync('x');
        Process.runSync('chmod', ['0500', stuck.path]);
        final r = await t.req('DELETE', '/spaces/$space', as: 'carol');
        final trash = Directory('${t.data}/spaces')
            .listSync()
            .whereType<Directory>()
            .where((d) => d.path.contains('.deleted-$space-'))
            .toList();
        for (final d in trash) {
          Process.runSync('chmod', ['-R', '0700', d.path]);
        }
        expect(r.status, 200, reason: '$r');
        expect(t.store.spaceIds, isNot(contains(space)));
        expect(t.hub.events.after(0).last.type, EventType.spaceDelete);
        expect(t.logs.any((l) => l.contains('left behind')), isTrue);
        expect((await t.get('/spaces/$space')).status, anyOf(404, 410));
        // the next start finishes the job
        await t.restart();
        expect(trash.any((d) => d.existsSync()), isFalse);
        expect(t.store.spaceIds, isNot(contains(space)));
      },
      // root ignores the permission
      skip: Platform.isWindows || Platform.environment['USER'] == 'root'
          ? 'needs POSIX permissions and a non-root user'
          : false,
    );

    test('creation failed after space.json: the space does not reappear on restart', () async {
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
