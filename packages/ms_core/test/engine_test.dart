// Engine tests against the fake hub. The names cite the rules of
// docs/spec/behaviour.md that they verify.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:test/test.dart';

import 'package:ms_core/testing/fake_hub.dart';

void main() {
  late FakeHub hub;
  late HubClient client;
  late HashPool pool;
  late Directory tmp;
  late String space;

  setUpAll(() => pool = HashPool.spawn(2));
  tearDownAll(() => pool.close());

  setUp(() async {
    hub = await FakeHub.start();
    client = HubClient(hub.uri, idleTimeout: const Duration(seconds: 2));
    tmp = Directory.systemTemp.createTempSync('ms_engine');
    space = hub.createSpace('Survival');
  });

  tearDown(() async {
    client.close(force: true);
    await hub.close();
    tmp.deleteSync(recursive: true);
  });

  SyncEngine engine(String name) => SyncEngine(
    client,
    space,
    '${tmp.path}/$name',
    pool: pool,
    retryDelay: const Duration(milliseconds: 10),
  );

  File put(String dir, String rel, String content) => File('${tmp.path}/$dir/$rel')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  String read(String dir, String rel) => File('${tmp.path}/$dir/$rel').readAsStringSync();
  bool exists(String dir, String rel) => File('${tmp.path}/$dir/$rel').existsSync();

  Future<PushResult> push(String dir, {bool confirm = false}) async {
    final lock = await client.acquireLock(space, const LockInfo());
    try {
      return await engine(dir).push(lock: lock, confirmMassDelete: confirm);
    } finally {
      await client.releaseLock(space, lock.token);
    }
  }

  /// What the engine writes in the log from here to the end of the test.
  List<String> logged() {
    final out = <String>[];
    final sub = Logger.root.onRecord.listen((r) => out.add('${r.level.name} ${r.message}'));
    addTearDown(sub.cancel);
    return out;
  }

  TypeMatcher<SyncException> kind(SyncErrorKind k) =>
      isA<SyncException>().having((e) => e.kind, 'kind', k);

  test('uploaded blobs are not kept waiting on the cancel token', () async {
    // every blob used to add a listener to the token's future, which does
    // not complete in a normal push: each one kept its request and body
    // alive until the push ended (about 1 GB of memory per GB pushed)
    for (var i = 0; i < 12; i++) {
      put('a', 'f$i.txt', 'content $i ' * 200);
    }
    final ct = CancelToken();
    final lock = await client.acquireLock(space, const LockInfo());
    try {
      final r = await engine('a').push(lock: lock, cancel: ct);
      expect(r.uploaded, greaterThan(0));
    } finally {
      await client.releaseLock(space, lock.token);
    }
    expect(HubClient.debugAbortWaiters(ct.whenCancelled), 0);
  });

  test('B-PUSH-01 B-PUSH-16 push and pull between two folders', () async {
    put('a', 'server.properties', 'motd=1');
    put('a', 'world/level.dat', 'L1');
    put('a', 'logs/latest.log', 'escluso');
    final r = await push('a');
    expect(r.generation!.n, 1);
    expect(hub.head(space)!.manifest.files.keys, ['server.properties', 'world/level.dat']);

    final p = await engine('b').pull();
    expect(p.n, 1);
    expect(read('b', 'world/level.dat'), 'L1');
    expect(exists('b', 'logs/latest.log'), isFalse);

    // the local base is the generation just uploaded: the next push is empty
    expect((await push('a')).generation, isNull);
    expect(LocalState('${tmp.path}/a').loadBase(space)!.digest, hub.head(space)!.digest);
  });

  test('B-PUSH-20 every request carries X-MineSync', () async {
    put('a', 'x', '1');
    await push('a');
    await engine('b').pull();
    expect(hub.missingHeader, isEmpty);
  });

  test('B-PULL-01 B-PULL-02 local changes not uploaded block the pull (non-diverging)', () async {
    put('a', 'x', '1');
    await push('a');
    put('a', 'x', 'locale');
    await expectLater(
      engine('a').pull(),
      throwsA(kind(SyncErrorKind.dirtyLocal).having((e) => e.diverged, 'diverged', isFalse)),
    );
    expect(read('a', 'x'), 'locale');
    // fast-forward: push, then the pull goes through
    expect((await push('a')).generation!.n, 2);
    await engine('a').pull();
    expect(read('a', 'x'), 'locale');
  });

  test('B-PULL-03 diverging if someone else uploaded after the base', () async {
    put('a', 'x', '1');
    await push('a');
    hub.commitDirect(space, {'x': utf8.encode('di bob')});
    put('a', 'x', 'mio');
    await expectLater(
      engine('a').pull(),
      throwsA(kind(SyncErrorKind.dirtyLocal).having((e) => e.diverged, 'diverged', isTrue)),
    );
  });

  test('B-PULL-04 discarding local changes copies them to backup first', () async {
    put('a', 'x', '1');
    await push('a');
    hub.commitDirect(space, {'x': utf8.encode('di bob')});
    put('a', 'x', 'mio');
    final r = await engine('a').pull(discardLocal: true);
    expect(read('a', 'x'), 'di bob');
    expect(r.backup, isNotNull);
    expect(File('${r.backup}/x').readAsStringSync(), 'mio');
    expect(
      r.backup!.replaceAll(r'\', '/'),
      startsWith('${tmp.path.replaceAll(r'\', '/')}/a/.minesync/backup/'),
    );
  });

  test('B-PULL-05 files only missing locally are downloaded again', () async {
    put('a', 'x', '1');
    put('a', 'y', '2');
    await push('a');
    File('${tmp.path}/a/x').deleteSync();
    await engine('a').pull();
    expect(read('a', 'x'), '1');
  });

  test('B-PULL-06 B-PULL-07 interrupted pull: it repeats and saves the changes', () async {
    put('a', 'x', '1');
    put('a', 'big', 'B' * 1000);
    await push('a');
    final hb = hub.commitDirect(space, {'x': utf8.encode('2'), 'big': utf8.encode('C' * 1000)});
    await engine('b').pull().catchError((Object _) => throw StateError('primo pull'));
    // b has gen 2; now a is at 1. Simulates a pull of a interrupted halfway
    hub.stall.add(hb.manifest['big']!.h);
    await expectLater(engine('a').pull(), throwsA(isA<TransferStalled>()));
    expect(LocalState('${tmp.path}/a').loadPullTarget(), isNotNull);
    hub.stall.clear();
    put('a', 'x', 'modifica durante');
    final r = await engine('a').pull();
    expect(read('a', 'x'), '2');
    expect(read('a', 'big'), 'C' * 1000);
    expect(File('${r.backup}/x').readAsStringSync(), 'modifica durante');
    expect(LocalState('${tmp.path}/a').loadPullTarget(), isNull);
    expect((await push('a')).generation, isNull);
  });

  test('S1 pull.json left after a finished pull: it does not block saves', () async {
    put('a', 'x', '1');
    await push('a');
    hub.commitDirect(space, {'x': utf8.encode('2')});
    await engine('a').pull();
    final st = LocalState('${tmp.path}/a');
    final base = st.loadBase(space)!;
    expect(base.pull, isNotNull);
    // the deletion of pull.json failed (Defender, crash)
    await st.savePullTarget(PullTarget(base.n, base.digest, id: base.pull));
    put('a', 'x', '3');
    expect((await push('a')).generation, isNotNull);
    expect(st.loadPullTarget(), isNull);
  });

  test('the log says where the replaced local changes are, even if the pull then fails', () async {
    put('a', 'x', '1');
    await push('a');
    put('a', 'x', 'mio');
    hub.commitDirect(space, {'x': utf8.encode('di bob')});
    hub.corrupt.addAll(hub.head(space)!.manifest.blobs);
    final log = logged();
    await expectLater(
      engine('a').pull(discardLocal: true),
      throwsA(kind(SyncErrorKind.corruptDownload)),
    );
    final backups = ['${tmp.path}/a', '.minesync', 'backup'].join(Platform.pathSeparator);
    final backup = Directory(backups).listSync().single.path;
    expect(log, contains('INFO 1 local files copied to $backup before the pull replaces them'));
  });

  test('S1 a pull.json that cannot be deleted is in the log; a missing one is not', () async {
    final state = LocalState('${tmp.path}/a');
    final log = logged();
    await state.clearPullTarget();
    expect(log, isEmpty);
    // a folder with something in it is not deleted, as a file held open on
    // Windows
    put('a', '.minesync/pull.json/held', '');
    await state.clearPullTarget();
    expect(log, ['WARNING pull.json not deleted: ${state.dir}']);
  });

  test('S1 pull.json of another pull: it stays interrupted', () async {
    put('a', 'x', '1');
    await push('a');
    final st = LocalState('${tmp.path}/a');
    final base = st.loadBase(space)!;
    await st.savePullTarget(PullTarget(base.n, base.digest, id: 'altro'));
    put('a', 'x', '3');
    await expectLater(push('a'), throwsA(kind(SyncErrorKind.staleBase)));
  });

  test(
    'S6 a deletion the pull cannot make: the pull fails and the push does not resurrect it',
    () async {
      put('a', 'x', '1');
      put('a', 'sub/old', 'gone on the hub');
      await push('a');
      hub.commitDirect(space, {'x': utf8.encode('2')});
      // a file the pull cannot delete, as on Windows when another program
      // holds it: a read-only folder makes the deletion fail here too
      final sub = '${tmp.path}/a/sub';
      Process.runSync('chmod', ['555', sub]);
      addTearDown(() => Process.runSync('chmod', ['755', sub]));
      await expectLater(engine('a').pull(), throwsA(isA<FileSystemException>()));
      expect(read('a', 'x'), '2');
      expect(LocalState('${tmp.path}/a').loadPullTarget(), isNotNull);
      // the base was not moved on: the push does not upload the file again
      await expectLater(push('a'), throwsA(kind(SyncErrorKind.staleBase)));
      expect(hub.head(space)!.manifest['sub/old'], isNull);
      // once the file can go, the pull resumes and finishes
      Process.runSync('chmod', ['755', sub]);
      await engine('a').pull();
      expect(exists('a', 'sub/old'), isFalse);
      expect(LocalState('${tmp.path}/a').loadPullTarget(), isNull);
      expect((await push('a')).generation, isNull);
    },
    testOn: '!windows',
  );

  test('B-PULL-08 generation rewritten with the same number: unknown base', () async {
    put('a', 'x', '1');
    await push('a');
    hub.rewriteHead(space, {'x': utf8.encode('backup vecchio')});
    put('a', 'x', 'mio');
    await expectLater(engine('a').pull(), throwsA(kind(SyncErrorKind.dirtyLocal)));
    await expectLater(push('a'), throwsA(kind(SyncErrorKind.staleBase)));
  });

  test('B-PULL-09 manifest with dangerous paths rejected, nothing written', () async {
    // the fake hub accepts only valid manifests: simulated by altering the response
    final evil = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => evil.close(force: true));
    evil.listen((req) async {
      final segs = req.uri.pathSegments;
      req.response.headers.contentType = ContentType.json;
      if (segs.last == 'survival') {
        req.response.write(
          '{"id":"survival","name":"S","profile":"minecraft","createdAt":0,"lock":null,'
          '"head":{"n":1,"parent":0,"digest":"${'0' * 64}","authorId":"x","author":"x","message":"",'
          '"ts":0,"kind":"push","stats":{"files":1,"size":1}},"exclusions":[],"ownExclusions":[]}',
        );
      } else {
        req.response.write(
          '{"n":1,"parent":0,"digest":"${'0' * 64}","authorId":"x","author":"x","message":"",'
          '"ts":0,"kind":"push","stats":{"files":1,"size":1},'
          '"manifest":{"../evil":{"size":1,"h":"${'a' * 64}"}}}',
        );
      }
      await req.response.close();
    });
    final c = HubClient(Uri.parse('http://127.0.0.1:${evil.port}/'));
    addTearDown(() => c.close(force: true));
    final e = SyncEngine(c, 'survival', '${tmp.path}/z', pool: pool);
    await expectLater(e.pull(), throwsA(kind(SyncErrorKind.badManifest)));
    expect(File('${tmp.path}/evil').existsSync(), isFalse);
  });

  test(
    'B-GUARD-04 push from an empty folder against a full hub: rejected without requests',
    () async {
      put('a', 'x', '1');
      await push('a');
      File('${tmp.path}/a/x').deleteSync();
      hub.calls.clear();
      await expectLater(push('a'), throwsA(kind(SyncErrorKind.massDelete)));
      expect(hub.calls.keys.where((k) => k.contains('pushes')), isEmpty);
    },
  );

  test('B-GUARD-01 hub guard: more than half of the files', () async {
    for (var i = 0; i < 30; i++) {
      put('a', 'f$i', '$i');
    }
    await push('a');
    for (var i = 0; i < 20; i++) {
      File('${tmp.path}/a/f$i').deleteSync();
    }
    await expectLater(push('a'), throwsA(kind(SyncErrorKind.massDelete)));
  });

  test('B-GUARD-01 space threshold from the hub: the client stops before uploading', () async {
    for (var i = 0; i < 10; i++) {
      put('a', 'f$i', '$i');
    }
    await push('a');
    hub.setSettings(
      space,
      const SpaceSettings(
        protection: ProtectionSettings(massDeleteRatio: 0.2, massDeleteMinFiles: 5),
      ),
    );
    for (var i = 0; i < 3; i++) {
      File('${tmp.path}/a/f$i').deleteSync();
    }
    hub.calls.clear();
    await expectLater(
      push('a'),
      throwsA(
        kind(
          SyncErrorKind.massDelete,
        ).having((e) => e.removed.toSet(), 'removed', {'f0', 'f1', 'f2'}),
      ),
    );
    expect(hub.calls.keys.where((k) => k.contains('pushes')), isEmpty);
    // with the confirmation (admin) it goes through
    hub.admin = true;
    expect((await push('a', confirm: true)).generation!.n, 2);
    // factory threshold (0.5, 20 files): 3 out of 7 do not reach it
    hub.setSettings(space, null);
    File('${tmp.path}/a/f3').deleteSync();
    expect((await push('a')).generation!.n, 3);
  });

  test('B-GUARD-05 B-GUARD-06 empty hub: rejects a full folder, accepts an empty one', () async {
    put('a', 'x', '1');
    await expectLater(engine('a').pull(), throwsA(kind(SyncErrorKind.dirtyLocal)));
    await expectLater(
      engine('a').pull(discardLocal: true),
      throwsA(kind(SyncErrorKind.emptyRemote)),
    );
    expect(read('a', 'x'), '1');
    final r = await engine('vuota').pull();
    expect(r.n, 0);
  });

  test('B-GUARD-07 old base: push rejected without requests', () async {
    put('a', 'x', '1');
    await push('a');
    hub.commitDirect(space, {'x': utf8.encode('2')});
    put('a', 'x', '3');
    hub.calls.clear();
    await expectLater(push('a'), throwsA(kind(SyncErrorKind.staleBase)));
    expect(hub.calls.keys.where((k) => k.contains('pushes')), isEmpty);
  });

  test('B-GUARD-08 local cache lost with a non-empty hub: push rejected', () async {
    put('a', 'x', '1');
    await push('a');
    Directory('${tmp.path}/a/.minesync').deleteSync(recursive: true);
    await expectLater(push('a'), throwsA(kind(SyncErrorKind.staleBase)));
  });

  void compressibleAndJar() {
    put('a', 'world/data/testo.dat', 'blocks and scores ' * 5000);
    // the start of a zip (jar): not even tried
    File('${tmp.path}/a/mods/x.jar')
      ..createSync(recursive: true)
      ..writeAsBytesSync([0x50, 0x4b, 0x03, 0x04, ...List.filled(5000, 1)]);
  }

  test('B-STORE-15 blobs that compress travel as zstd, already compressed ones do not', () async {
    compressibleAndJar();
    final r = await push('a');
    expect(r.generation!.n, 1);
    expect(hub.zstdPuts, 1);
    expect(hub.gzipPuts, 0);
    await engine('b').pull();
    expect(hub.zstdGets, greaterThan(0));
    expect(read('b', 'world/data/testo.dat'), 'blocks and scores ' * 5000);
    expect(File('${tmp.path}/b/mods/x.jar').readAsBytesSync().length, 5004);
  });

  test('B-STORE-15 a hub before 0.1.8 (no encodings at begin) gets gzip', () async {
    hub
      ..encodings = null
      ..serveZstd = false;
    compressibleAndJar();
    expect((await push('a')).generation!.n, 1);
    expect(hub.gzipPuts, 1);
    expect(hub.zstdPuts, 0);
    await engine('b').pull();
    expect(read('b', 'world/data/testo.dat'), 'blocks and scores ' * 5000);
  });

  test(
    'B-STORE-15 a zstd download that decodes to other bytes is retried and then fails',
    () async {
      put('a', 'world/data/testo.dat', 'blocks and scores ' * 5000);
      await push('a');
      final h = hub.head(space)!;
      expect(h.n, 1);
      // served zstd of corrupted bytes: the frame decodes, the hash does not match
      hub.corrupt.addAll(hub.blobs.keys);
      await expectLater(engine('b').pull(), throwsA(kind(SyncErrorKind.corruptDownload)));
      expect(exists('b', 'world/data/testo.dat'), isFalse);
    },
  );

  test('B-STORE-15 download progress counts the blob bytes, not the compressed ones', () async {
    put('a', 'world/data/testo.dat', 'blocks and scores ' * 5000);
    await push('a');
    var got = 0;
    final n = await client.downloadBlob(
      hub.blobs.keys.single,
      (_) {},
      size: 18 * 5000,
      onProgress: (b) => got += b,
    );
    expect(n, 18 * 5000);
    expect(got, 18 * 5000);
    expect(hub.zstdGets, 1);
  });

  group('B-STORE-15 zstd', () {
    test('round trip, content size in the header', () async {
      final raw = Uint8List.fromList(List.generate(600000, (i) => i % 13));
      final z = (await compressIfWorth(raw, BlobCoding.zstd))!;
      expect(z.length, lessThan(raw.length ~/ 10));
      expect(zstdContentSize(z), raw.length);
      expect(zstdDecode(z, raw.length), raw);
      expect(await zstdDecodeAsync(z, raw.length), raw);
    });

    test('a frame holding another size, or expanding beyond it, is refused', () {
      final z = zstdEncode(Uint8List(2 << 20));
      expect(() => zstdDecode(z, 1000), throwsFormatException);
      expect(() => zstdDecode(z, (2 << 20) + 1), throwsFormatException);
      expect(() => zstdDecode(Uint8List.fromList([1, 2, 3, 4, 5, 6]), 6), throwsFormatException);
    });

    test('not a frame: no content size', () {
      expect(zstdContentSize(Uint8List.fromList([1, 2, 3, 4, 5, 6])), isNull);
      expect(zstdContentSize(Uint8List(3)), isNull);
    });

    test('random data, too small or already compressed: null', () async {
      final rng = Random(7);
      final noise = Uint8List.fromList(List.generate(200000, (_) => rng.nextInt(256)));
      expect(await compressIfWorth(noise, BlobCoding.zstd), isNull);
      expect(await compressIfWorth(Uint8List(100), BlobCoding.zstd), isNull);
      expect(await compressIfWorth(zstdEncode(Uint8List(50000)), BlobCoding.zstd), isNull);
    });
  });

  group('B-STORE-15 gzipIfWorth', () {
    test('repeated text: compressed and decompressible', () async {
      final raw = Uint8List.fromList(utf8.encode('abc' * 10000));
      final z = (await gzipIfWorth(raw))!;
      expect(z.length, lessThan(raw.length ~/ 10));
      expect(gzip.decode(z), raw);
    });

    test('large blob: compressed in another isolate', () async {
      final raw = Uint8List.fromList(List.generate(1 << 20, (i) => i % 7));
      expect(gzip.decode((await gzipIfWorth(raw))!), raw);
    });

    test('random data, too small or already compressed: null', () async {
      final rng = Random(7);
      final noise = Uint8List.fromList(List.generate(200000, (_) => rng.nextInt(256)));
      expect(await gzipIfWorth(noise), isNull);
      expect(await gzipIfWorth(Uint8List(100)), isNull);
      expect(await gzipIfWorth(Uint8List.fromList(gzip.encode(List.filled(50000, 0)))), isNull);
    });
  });

  test('B-PUSH-13 commit response lost: the same push is retried', () async {
    put('a', 'x', '1');
    hub.dropNextCommitResponse = true;
    final r = await push('a');
    expect(r.generation!.n, 1);
    expect(hub.head(space)!.n, 1);
    expect((await push('a')).generation, isNull);
  });

  test(
    'B-PUSH-13 commit response lost beyond the retries: next round the generation is recognised as its own',
    () async {
      put('a', 'x', '1');
      hub.dropCommitResponses = 100;
      await expectLater(push('a'), throwsA(isA<HubUnreachable>()));
      expect(hub.head(space)!.n, 1);
      hub.dropCommitResponses = 0;
      // no staleBase and nothing to upload: the head is one's own push
      expect((await push('a')).generation, isNull);
      put('a', 'x', '2');
      expect((await push('a')).generation!.n, 2);
      expect(File('${tmp.path}/a/.minesync/inflight.json').existsSync(), isFalse);
    },
  );

  test(
    'B-PUSH-13 commit never reached the hub: the record is discarded and the push restarts',
    () async {
      put('a', 'x', '1');
      hub.down = true;
      await expectLater(push('a'), throwsA(anything));
      hub.down = false;
      expect((await push('a')).generation!.n, 1);
    },
  );

  test('B-PUSH-15 B-PUSH-04 lock stolen during the push: no commit', () async {
    put('a', 'x', '1');
    final lock = await client.acquireLock(space, const LockInfo());
    hub.stealLock(space, 'bob');
    await expectLater(engine('a').push(lock: lock), throwsA(kind(SyncErrorKind.lockLost)));
    expect(hub.head(space), isNull);
  });

  test('B-LOCK-12 B-LOCK-16 the keeper keeps the lock alive and notices its loss', () async {
    hub.heartbeatMs = 50;
    final lock = await client.acquireLock(space, const LockInfo());
    final ct = CancelToken();
    final k = LockKeeper(client, space, lock, cancel: ct)..start();
    await Future<void>.delayed(const Duration(milliseconds: 220));
    expect(k.beats, greaterThanOrEqualTo(2));
    hub.stealLock(space, 'bob');
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(ct.isCancelled, isTrue);
    expect(ct.reason!.kind, SyncErrorKind.lockLost);
    k
      ..stop()
      ..stop();
  });

  test('B-PUSH-18 only the execute bit: push and pull like chmod', () async {
    put('a', 'run.sh', '#!/bin/sh');
    await push('a');
    await engine('b').pull();
    await Process.run('chmod', ['+x', '${tmp.path}/a/run.sh']);
    expect((await push('a')).generation!.n, 2);
    hub.calls.clear();
    await engine('b').pull();
    expect(hub.calls.keys.where((k) => k.startsWith('GET blobs')), isEmpty);
    expect(FileStat.statSync('${tmp.path}/b/run.sh').mode & 0x40, isNonZero);
  }, testOn: '!windows');

  test('B-PUSH-19 unreadable file: the push keeps the hub version', () async {
    put('a', 'x', '1');
    put('a', 'locked.dat', 'segreto');
    await push('a');
    put('a', 'x', '2');
    await Process.run('chmod', ['000', '${tmp.path}/a/locked.dat']);
    addTearDown(() => Process.runSync('chmod', ['644', '${tmp.path}/a/locked.dat']));
    final r = await push('a');
    expect(r.kept, ['locked.dat']);
    expect(hub.head(space)!.manifest.files.keys, containsAll(['x', 'locked.dat']));
  }, testOn: '!windows');

  test('corrupted download: retry and then error, no file written', () async {
    put('a', 'x', 'contenuto');
    await push('a');
    hub.corrupt.add(hub.head(space)!.manifest['x']!.h);
    await expectLater(engine('b').pull(), throwsA(kind(SyncErrorKind.corruptDownload)));
    expect(exists('b', 'x'), isFalse);
    expect(
      Directory(
        '${tmp.path}/b',
      ).listSync(recursive: true).where((e) => e.path.endsWith(partSuffix)),
      isEmpty,
    );
  });

  test('B-PUSH-26 stalled download: the watchdog interrupts it', () async {
    put('a', 'x', 'contenuto');
    await push('a');
    hub.stall.add(hub.head(space)!.manifest['x']!.h);
    final sw = Stopwatch()..start();
    await expectLater(engine('b').pull(), throwsA(isA<TransferStalled>()));
    expect(sw.elapsed, lessThan(const Duration(seconds: 30)));
  });

  test('large file: the pull reuses the unchanged local chunks', () async {
    final data = List.generate(6 << 20, (i) => (i * 7 + (i >> 11)) & 0xff);
    File('${tmp.path}/a/world/region/r.0.0.mca')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data);
    await push('a');
    await engine('b').pull();
    // changes a few bytes in the middle and uploads
    data[3 << 20] ^= 0xff;
    File('${tmp.path}/a/world/region/r.0.0.mca').writeAsBytesSync(data);
    final r = await push('a');
    expect(r.uploaded, lessThanOrEqualTo(2));
    hub.calls.clear();
    await engine('b').pull();
    expect(hub.calls['GET blobs'] ?? 0, lessThanOrEqualTo(2));
    expect(File('${tmp.path}/b/world/region/r.0.0.mca').readAsBytesSync(), data);
  });

  test('B-PULL-12 empty folders pruned, excluded ones not', () async {
    put('a', 'world/dim/x', '1');
    put('a', 'keep', '1');
    await push('a');
    await engine('b').pull();
    File('${tmp.path}/a/world/dim/x').deleteSync();
    await push('a');
    Directory('${tmp.path}/b/backups').createSync();
    await engine('b').pull();
    expect(Directory('${tmp.path}/b/world').existsSync(), isFalse);
    expect(Directory('${tmp.path}/b/backups').existsSync(), isTrue);
  });

  test(
    'B-PULL-14 file unreadable locally and changed on the hub: the pull stops, discarding does not overwrite it',
    () async {
      put('a', 'x', '1');
      put('a', 'y', '1');
      await push('a');
      hub.commitDirect(space, {'x': utf8.encode('di bob'), 'y': utf8.encode('1')});
      put('a', 'x', 'mio, mai caricato');
      await Process.run('chmod', ['000', '${tmp.path}/a/x']);
      addTearDown(() => Process.runSync('chmod', ['644', '${tmp.path}/a/x']));
      await expectLater(
        engine('a').pull(),
        throwsA(kind(SyncErrorKind.dirtyLocal).having((e) => e.changed, 'changed', ['x'])),
      );
      // discard: without a copy nothing is overwritten
      final r = await engine('a').pull(discardLocal: true);
      expect(r.warnings, contains('unreadable kept: x'));
      await Process.run('chmod', ['644', '${tmp.path}/a/x']);
      expect(read('a', 'x'), 'mio, mai caricato');
      // now that it can be read, it is a local change like the others
      await expectLater(engine('a').pull(), throwsA(kind(SyncErrorKind.dirtyLocal)));
    },
    testOn: '!windows',
  );

  test('B-PULL-14 unreadable file unchanged on the hub: the pull leaves it as it is', () async {
    put('a', 'x', '1');
    put('a', 'y', '1');
    await push('a');
    hub.commitDirect(space, {'x': utf8.encode('1'), 'y': utf8.encode('2')});
    put('a', 'x', 'mio');
    await Process.run('chmod', ['000', '${tmp.path}/a/x']);
    addTearDown(() => Process.runSync('chmod', ['644', '${tmp.path}/a/x']));
    final r = await engine('a').pull();
    expect(r.written, 1);
    expect(read('a', 'y'), '2');
    await Process.run('chmod', ['644', '${tmp.path}/a/x']);
    expect(read('a', 'x'), 'mio');
  }, testOn: '!windows');

  test('B-PULL-14 case duplicate discarded: it ends up in the backup', () async {
    put('a', 'foo.json', '1');
    await push('a');
    put('a', 'foo.json', 'modificato');
    put('a', 'Foo.json', 'altro');
    final r = await engine('a').pull(discardLocal: true);
    expect(File('${r.backup}/foo.json').readAsStringSync(), 'modificato');
    expect(File('${r.backup}/Foo.json').readAsStringSync(), 'altro');
    expect(read('a', 'foo.json'), '1');
    expect(exists('a', 'Foo.json'), isFalse);
  }, testOn: 'linux');

  test('B-PULL-15 folder renamed on the hub: the pieces are reused from disk', () async {
    final data = List.generate(6 << 20, (i) => (i * 7 + (i >> 11)) & 0xff);
    File('${tmp.path}/a/world/region/r.0.0.mca')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data);
    put('a', 'world/level.dat', 'L');
    await push('a');
    await engine('b').pull();
    Directory('${tmp.path}/a/world').renameSync('${tmp.path}/a/world2');
    await push('a');
    hub.calls.clear();
    final r = await engine('b').pull();
    expect(r.deleted, 2);
    expect(hub.calls['GET blobs'] ?? 0, 0);
    expect(File('${tmp.path}/b/world2/region/r.0.0.mca').readAsBytesSync(), data);
    expect(Directory('${tmp.path}/b/world').existsSync(), isFalse);
  });

  test('B-PULL-16 temporaries of interrupted writes deleted by the pull', () async {
    put('a', 'world/r.mca', 'r');
    await push('a');
    final old = DateTime.now().subtract(const Duration(minutes: 5));
    put('b', 'world/r.mca.abc123$partSuffix', 'parziale').setLastModifiedSync(old);
    put('b', 'old/x.zz$partSuffix', 'parziale').setLastModifiedSync(old);
    final fresh = put('b', 'world/in-corso$partSuffix', 'adesso');
    await engine('b').pull();
    expect(exists('b', 'world/r.mca.abc123$partSuffix'), isFalse);
    expect(Directory('${tmp.path}/b/old').existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
    expect(read('b', 'world/r.mca'), 'r');
  });

  test('B-PULL-17 after a pull the cache keeps the scan hashes', () async {
    for (var i = 0; i < 5; i++) {
      put('a', 'f$i', '$i');
    }
    await push('a');
    // same folder without .minesync, with one file fewer
    for (var i = 1; i < 5; i++) {
      put('b', 'f$i', '$i');
    }
    await engine('b').pull();
    final cache = HashCache.load(LocalState('${tmp.path}/b').cachePath);
    expect(cache.entries.keys.toSet(), {'f0', 'f1', 'f2', 'f3', 'f4'});
  });

  test('B-PUSH-21 snapshot without network: the known exclusions are enough', () async {
    put('a', 'x', '1');
    final e = engine('a');
    final lock = await client.acquireLock(space, const LockInfo());
    await e.push(lock: lock);
    put('a', 'x', '2');
    hub.down = true;
    hub.calls.clear();
    final snap = await e.snapshot();
    expect(snap, isNotNull);
    expect(hub.calls, isEmpty);
    hub.down = false;
    final r = await e.pushSnapshot(lock: lock);
    expect(r!.generation!.n, 2);
    await client.releaseLock(space, lock.token);
  });

  test(
    'B-SESSION-31 beatNow with a beat in flight: another starts with the new information',
    () async {
      hub.heartbeatMs = 60000;
      final lock = await client.acquireLock(space, const LockInfo());
      final gate = Completer<Object?>();
      final ready = <Object?>[];
      hub.stubs['POST spaces/$space/lock/heartbeat'] = (_, body) {
        ready.add(((body! as Map<String, Object?>)['info']! as Map<String, Object?>)['ready']);
        return ready.length == 1 ? gate.future : {'ok': true};
      };
      var now = false;
      final k = LockKeeper(
        client,
        space,
        lock,
        cancel: CancelToken(),
        info: () => LockInfo(ready: now),
      );
      addTearDown(k.stop);
      k.beatNow();
      for (var i = 0; i < 200 && ready.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      now = true;
      k.beatNow();
      gate.complete({'ok': true});
      for (var i = 0; i < 200 && ready.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(ready, [false, true]);
    },
  );
}
