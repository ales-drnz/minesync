// Automatic retention and blob GC (RET and GC rules).
import 'dart:io';
import 'dart:typed_data';

import 'package:minesync_hub/minesync_hub.dart';
import 'package:minesync_hub/testing/fake_clock.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestHub t;
  late String space;

  Future<void> boot({DateTime? start, StoreOptions? options}) async {
    t = await TestHub.start(clock: FakeClock(start), options: options);
    space = await t.createSpace('World A');
  }

  tearDown(() => t.close());

  String hashOf(List<int> b) => sha256Hex(Uint8List.fromList(b));
  bool stored(List<int> b) => t.store.blobs.has(hashOf(b));
  Future<List<int>> history() async {
    final r = await t.get('/spaces/$space/generations?limit=500');
    return [for (final g in r.obj['generations']! as List) (g as Map)['n'] as int];
  }

  Future<void> history0(int keepLast, {int keepHours = 0, int keepDays = 0}) async {
    final r = await t.req(
      'PATCH',
      '/settings/history',
      as: 'carol',
      body: {'keepLast': keepLast, 'keepHours': keepHours, 'keepDays': keepDays},
    );
    expect(r.status, 200, reason: '$r');
  }

  test('B-RET-01 retention never deletes generations younger than 24 h', () async {
    await boot();
    await t.req('PATCH', '/settings/history', as: 'carol', body: {'keepLast': 3});
    final world = noise(5000);
    await t.push(space, {'world/level.dat': world});
    for (var i = 0; i < 30; i++) {
      await t.req('PATCH', '/spaces/$space', as: 'carol', body: {});
      expect((await t.push(space, {'world/level.dat': world})).status, 200);
      t.clock.advance(const Duration(minutes: 5));
    }
    final rep = await t.store.maintenance();
    expect(rep.error, isNull);
    expect(rep.generationsDeleted, 0);
    expect(await history(), hasLength(31));
    expect(stored(world), isTrue);
  });

  test(
    'B-RET-02 beyond 24 h: the last keepLast plus the most recent of each day for 7 days',
    () async {
      final now = DateTime(2026, 6, 15, 12);
      await boot(start: now.subtract(const Duration(days: 20)));
      await t.req('PATCH', '/settings/history', as: 'carol', body: {'keepLast': 2});
      final blobs = <List<int>>[];
      Future<void> gen(int i) async {
        blobs.add(bytes('gen $i'));
        expect((await t.push(space, {'f': blobs.last})).status, 200);
      }

      // 20 d, 20 d, 3 d, 3 d, 2 d, 1 d, now, now
      await gen(1);
      await gen(2);
      t.clock.advance(const Duration(days: 17));
      await gen(3);
      t.clock.advance(const Duration(minutes: 1));
      await gen(4);
      t.clock.advance(const Duration(days: 1));
      await gen(5);
      t.clock.advance(const Duration(days: 1));
      await gen(6);
      t.clock.setWall(now);
      await gen(7);
      await gen(8);
      final rep = await t.store.maintenance();
      expect(rep.generationsDeleted, 3);
      expect(await history(), [8, 7, 6, 5, 4]);
      expect(stored(blobs[0]), isFalse);
      expect(stored(blobs[2]), isFalse);
      expect(stored(blobs[3]), isTrue);
      // pure computation: same answer
      final ts = <int, int>{};
      for (final g in t.store.listSpaces()) {
        expect(g.head!.n, 8);
      }
      ts.addAll({
        1: now.subtract(const Duration(days: 20)).millisecondsSinceEpoch,
        2: now.subtract(const Duration(days: 20)).millisecondsSinceEpoch,
        3: now.subtract(const Duration(days: 3)).millisecondsSinceEpoch,
        4: now.subtract(const Duration(days: 3)).millisecondsSinceEpoch,
        5: now.subtract(const Duration(days: 2)).millisecondsSinceEpoch,
        6: now.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
        7: now.millisecondsSinceEpoch,
        8: now.millisecondsSinceEpoch,
      });
      final s = Settings.defaults().withValues('history', {'keepLast': 2});
      expect(HubStore.retained(ts, head: 8, s: s, now: now), {4, 5, 6, 7, 8});
    },
  );

  test(
    'B-RET-03 retention runs on its own after commits and does not block heartbeat and commit',
    () async {
      await boot(options: const StoreOptions(maintenanceDelay: Duration(milliseconds: 20)));
      await history0(1);
      final old = bytes('vecchio');
      await t.push(space, {'a': old});
      await t.push(space, {'a': bytes('nuovo')});
      final tok = t.tokens['$space/alice']!;
      // heartbeat and push while maintenance may run
      for (var i = 0; i < 5; i++) {
        final hb = await t.req('POST', '/spaces/$space/lock/heartbeat', body: {'token': tok});
        expect(hb.status, 200);
        expect((await t.push(space, {'a': bytes('n$i')})).status, 200);
      }
      await eventually(() => !stored(old));
      await eventually(() => t.hub.events.after(0).any((e) => e.type == 'gc'));
      // the last scheduled maintenance (after commit 7) may still be
      // running
      final end = DateTime.now().add(const Duration(seconds: 5));
      while ((await history()).length > 1 && DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(await history(), [7]);
    },
  );

  test('B-GC-01 keepLast 2 out of 5 generations: 2 remain and only their blobs', () async {
    await boot();
    final bs = [for (var i = 0; i < 5; i++) bytes('blob $i')];
    for (final b in bs) {
      await t.push(space, {'f': b});
    }
    await history0(2);
    final rep = await t.store.maintenance();
    expect(rep.generationsDeleted, 3);
    expect(rep.blobsDeleted, 3);
    expect(await history(), [5, 4]);
    expect([for (final b in bs) stored(b)], [false, false, false, true, true]);
    expect(File('${t.data}/spaces/$space/generations/1.json').existsSync(), isFalse);
  });

  test('B-GC-03 referenced chunks are never deleted', () async {
    await boot();
    final c1 = noise(1000, 3), c2 = noise(1000, 4);
    final whole = [...c1, ...c2];
    final tok = await t.lock(space);
    final b = await t.req(
      'POST',
      '/spaces/$space/pushes',
      body: PushBegin(
        parent: 0,
        parentDigest: emptyDigest,
        lockToken: tok,
        manifest: Manifest({
          'r.mca': FileEntry(
            size: 2000,
            h: hashOf(whole),
            chunks: [Chunk(hashOf(c1), 1000), Chunk(hashOf(c2), 1000)],
          ),
        }),
      ).toJson(),
    );
    final pid = b.obj['pushId']! as String;
    await t.req('PUT', '/pushes/$pid/blobs/${hashOf(c1)}', raw: c1);
    await t.req('PUT', '/pushes/$pid/blobs/${hashOf(c2)}', raw: c2);
    expect((await t.req('POST', '/pushes/$pid/commit')).status, 200);
    await t.store.maintenance();
    expect(stored(c1) && stored(c2), isTrue);
  });

  test(
    'B-GC-04 the blobs of an open push (uploaded or deduplicated) survive GC and retention',
    () async {
      await boot();
      final old = bytes('dedup');
      await t.push(space, {'a': old});
      await t.push(space, {'a': bytes('altro')});
      final h = await t.head(space);
      final fresh = bytes('appena caricato');
      final b = await t.req(
        'POST',
        '/spaces/$space/pushes',
        body: PushBegin(
          parent: h.n,
          parentDigest: h.digest,
          lockToken: t.tokens['$space/alice']!,
          manifest: manifestOf({'a': old, 'b': fresh}),
        ).toJson(),
      );
      final pid = b.obj['pushId']! as String;
      expect(b.obj['missing'], [hashOf(fresh)]);
      await t.req('PUT', '/pushes/$pid/blobs/${hashOf(fresh)}', raw: fresh);
      await history0(1);
      final rep = await t.store.maintenance();
      expect(rep.generationsDeleted, 1); // generation 1, the only one with "dedup"
      expect(stored(old), isTrue);
      expect(stored(fresh), isTrue);
      expect((await t.req('POST', '/pushes/$pid/commit')).status, 200);
      // even after a restart the open session protects its blobs
      final h2 = await t.head(space);
      final keep = bytes('dopo il riavvio');
      final b2 = await t.req(
        'POST',
        '/spaces/$space/pushes',
        body: PushBegin(
          parent: h2.n,
          parentDigest: h2.digest,
          lockToken: t.tokens['$space/alice']!,
          manifest: manifestOf({'k': keep}),
        ).toJson(),
      );
      final pid2 = b2.obj['pushId']! as String;
      await t.req('PUT', '/pushes/$pid2/blobs/${hashOf(keep)}', raw: keep);
      await t.restart();
      await t.store.maintenance();
      expect(stored(keep), isTrue);
    },
  );

  test('B-GC-05 an unreadable generation stops the GC: nothing is deleted', () async {
    await boot();
    final bs = [for (var i = 0; i < 4; i++) bytes('b$i')];
    for (final b in bs) {
      await t.push(space, {'f': b});
    }
    await history0(1);
    File('${t.data}/spaces/$space/generations/2.json').writeAsStringSync('{rotto');
    final rep = await t.store.maintenance();
    expect(rep.error, contains('generation 2'));
    expect(rep.generationsDeleted, 0);
    expect(rep.blobsDeleted, 0);
    for (final b in bs) {
      expect(stored(b), isTrue);
    }
    expect(File('${t.data}/spaces/$space/generations/1.json').existsSync(), isTrue);
    expect(t.hub.events.after(0).any((e) => e.type == 'gc.error'), isTrue);
  });

  test('B-GC-06 B-GC-07 a push reusing an orphan blob while the GC runs keeps it', () async {
    await boot();
    // many orphans to lengthen the GC (list and delete yield the turn)
    final orphans = [for (var i = 0; i < 1500; i++) bytes('orfano $i')];
    final tok = await t.lock(space);
    final b = await t.req(
      'POST',
      '/spaces/$space/pushes',
      body: PushBegin(
        parent: 0,
        parentDigest: emptyDigest,
        lockToken: tok,
        manifest: manifestOf({for (var i = 0; i < orphans.length; i++) 'o/$i': orphans[i]}),
      ).toJson(),
    );
    final pid = b.obj['pushId']! as String;
    for (final o in orphans) {
      await t.req('PUT', '/pushes/$pid/blobs/${hashOf(o)}', raw: o);
    }
    await t.req('DELETE', '/pushes/$pid');
    // the GC starts; meanwhile a push reuses orphan 0 and commits
    final gc = t.store.maintenance();
    final r = await t.push(space, {'kept': orphans[0], 'new': bytes('nuovo')});
    expect(r.status, 200);
    final rep = await gc;
    expect(rep.error, isNull);
    final head = Generation.fromJson((await t.get('/spaces/$space/generations/head')).json);
    for (final h in head.manifest.blobs) {
      expect(t.store.blobs.has(h), isTrue, reason: 'blob of the head $h');
    }
    // the other orphans disappear (immediately or at the next GC)
    await t.store.maintenance();
    expect(stored(orphans[1]), isFalse);
    expect(stored(orphans[0]), isTrue);
  });

  test('B-GC-06 a commit begun before the GC keeps the blobs of the new head', () async {
    await boot();
    // another space with many generations lengthens the GC plan
    final other = await t.createSpace('World B');
    for (var g = 0; g < 4; g++) {
      final r = await t.push(other, {for (var i = 0; i < 1000; i++) 'f/$i': bytes('b $g $i')});
      expect(r.status, 200);
    }
    final tok = await t.lock(space);
    final fresh = bytes('nuovo blob');
    final hd = await t.head(space);
    final beg = await t.req(
      'POST',
      '/spaces/$space/pushes',
      body: PushBegin(
        parent: hd.n,
        parentDigest: hd.digest,
        lockToken: tok,
        manifest: manifestOf({'new': fresh}),
      ).toJson(),
    );
    final pid = beg.obj['pushId']! as String;
    await t.req('PUT', '/pushes/$pid/blobs/${hashOf(fresh)}', raw: fresh);
    final c = t.store.commit(alice, pid);
    final gc = t.store.maintenance();
    await c;
    expect((await gc).error, isNull);
    expect(stored(fresh), isTrue);
  });

  test('B-GC-06 a restore begun before the GC keeps the blobs of the generation', () async {
    await boot();
    await history0(1);
    final old = bytes('versione vecchia');
    await t.push(space, {'w': old});
    for (var i = 0; i < 3; i++) {
      await t.push(space, {'w': bytes('versione $i')});
    }
    // retention alone would delete generation 1 and its blob
    t.clock.advance(const Duration(days: 2));
    final other = await t.createSpace('World B');
    for (var g = 0; g < 4; g++) {
      await t.push(other, {for (var i = 0; i < 1000; i++) 'f/$i': bytes('b $g $i')});
    }
    final r = t.store.restore(alice, space, 1);
    final gc = t.store.maintenance();
    await r;
    expect((await gc).error, isNull);
    expect(stored(old), isTrue);
    final head = Generation.fromJson((await t.get('/spaces/$space/generations/head')).json);
    for (final h in head.manifest.blobs) {
      expect(t.store.blobs.has(h), isTrue);
    }
  });

  test(
    'B-GC-09 after a save, with no possible orphans, maintenance does not reread the generations',
    () async {
      await boot();
      for (var i = 0; i < 3; i++) {
        await t.push(space, {'f': bytes('v$i')});
      }
      expect((await t.store.maintenance()).error, isNull);
      // a spoiled generation would only be seen by rereading them all
      File('${t.data}/spaces/$space/generations/1.json').writeAsStringSync('{rotto');
      await t.push(space, {'f': bytes('v3')});
      expect((await t.store.maintenance()).error, isNull);
      // an abandoned push can leave orphan blobs: then everything is reread
      final tok = t.tokens['$space/alice']!;
      final hd = await t.head(space);
      final b = await t.req(
        'POST',
        '/spaces/$space/pushes',
        body: PushBegin(
          parent: hd.n,
          parentDigest: hd.digest,
          lockToken: tok,
          manifest: manifestOf({'g': bytes('orfano')}),
        ).toJson(),
      );
      await t.req('DELETE', '/pushes/${b.obj['pushId']}');
      expect((await t.store.maintenance()).error, contains('generation 1'));
    },
  );

  test('an automatic GC that fails is logged and announced with gc.error, once an hour', () async {
    await boot(options: const StoreOptions(maintenanceDelay: Duration(milliseconds: 10)));
    expect((await t.push(space, {'f': bytes('a')})).status, 200);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    // the generations folder can no longer be listed: retention throws
    final gens = '${t.data}/spaces/$space/generations';
    Directory(gens).renameSync('$gens.aside');
    File(gens).writeAsStringSync('');
    addTearDown(() {
      File(gens).deleteSync();
      Directory('$gens.aside').renameSync(gens);
    });
    List<HubEvent> errors() =>
        t.hub.events.after(0).where((e) => e.type == EventType.gcError).toList();
    t.store.scheduleMaintenance();
    await eventually(() => errors().isNotEmpty);
    expect(errors().single.data['error'], contains('generations'));
    expect(errors().single.data['generation'], isNull);
    expect(t.logs.any((l) => l.contains('retention/GC failed')), isTrue);
    // a second failure within the hour is only logged
    t.store.scheduleMaintenance();
    await eventually(() => t.logs.where((l) => l.contains('retention/GC failed')).length == 2);
    expect(errors(), hasLength(1));
    t.clock.advance(const Duration(hours: 1));
    t.store.scheduleMaintenance();
    await eventually(() => errors().length == 2);
  });
}
