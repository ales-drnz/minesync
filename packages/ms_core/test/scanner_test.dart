import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late HashPool pool;
  final ex = Exclusions(minecraftExclusions);

  setUpAll(() => pool = HashPool.spawn(2));
  tearDownAll(() => pool.close());
  setUp(() => root = Directory.systemTemp.createTempSync('ms_scan'));
  tearDown(() => root.deleteSync(recursive: true));

  File put(String rel, String content) => File('${root.path}/$rel')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  // date in the past: outside the "racy" window
  final past = DateTime.now().subtract(const Duration(minutes: 5));
  final later = past.add(const Duration(minutes: 1));

  Future<ScanResult> scan({HashCache? prior, List<String>? hashed}) => scanTree(
    root.path,
    ex,
    prior: prior,
    pool: pool,
    onFile: (rel, h) {
      if (h) hashed?.add(rel);
    },
  );

  test('B-SCAN-09 the walk does not depend on the busy event loop (interface)', () async {
    for (var i = 0; i < 3000; i++) {
      put('world/data/f$i.dat', 'x$i').setLastModifiedSync(past);
    }
    final first = await scan();
    expect(first.manifest.length, 3000);
    // like the UI isolate under load: every turn of the event loop
    // costs a few milliseconds
    final busy = Timer.periodic(Duration.zero, (_) {
      final sw = Stopwatch()..start();
      while (sw.elapsedMicroseconds < 3000) {}
    });
    addTearDown(busy.cancel);
    final sw = Stopwatch()..start();
    final again = await scan(prior: first.cache);
    busy.cancel();
    expect(again.manifest.length, 3000);
    expect(sw.elapsed, lessThan(const Duration(seconds: 6)), reason: '${sw.elapsed}');
  });

  test('manifest with exclusions and correct hashes', () async {
    put('server.properties', 'motd=ciao');
    put('world/level.dat', 'L');
    put('logs/latest.log', 'rumore');
    put('world/session.lock', 'x');
    put('world/x.minesyncpart', 'mezzo download');
    final r = await scan();
    expect(r.manifest.files.keys, ['server.properties', 'world/level.dat']);
    expect(r.manifest['world/level.dat']!.h, crypto.sha256.convert(utf8.encode('L')).toString());
    expect(r.unreadable, isEmpty);
  });

  test('the cache avoids re-reading unchanged files', () async {
    put('a.txt', 'uno').setLastModifiedSync(past);
    put('b.txt', 'due').setLastModifiedSync(past);
    final first = await scan();
    final hashed = <String>[];
    put('b.txt', 'DUE').setLastModifiedSync(later);
    final second = await scan(prior: first.cache, hashed: hashed);
    expect(hashed, ['b.txt']);
    expect(second.manifest['b.txt']!.h, crypto.sha256.convert(utf8.encode('DUE')).toString());
  });

  test('a just-modified file does not trust the cache the next round', () async {
    put('a.txt', 'uno'); // mtime = now: racy
    final first = await scan();
    expect(first.cache.entries['a.txt']!.racy, isTrue);
    final hashed = <String>[];
    await scan(prior: first.cache, hashed: hashed);
    expect(hashed, ['a.txt']);
  });

  test('the cache survives saving and reading', () async {
    put('a.txt', 'uno').setLastModifiedSync(past);
    final first = await scan();
    final path = '${root.path}/.minesync/cache.json';
    Directory('${root.path}/.minesync').createSync();
    await first.cache.save(path);
    final hashed = <String>[];
    await scan(prior: HashCache.load(path), hashed: hashed);
    expect(hashed, isEmpty);
    expect(HashCache.load('${root.path}/manca.json').entries, isEmpty);
  });

  test('.minesync folder never scanned', () async {
    put('.minesync/base.json', '{}');
    put('a', 'x');
    expect((await scan()).manifest.files.keys, ['a']);
  });

  test('non-portable names skipped and reported', () async {
    put('ok.txt', '1');
    put('what?.txt', '2');
    put('CON.txt', '3');
    final r = await scan();
    expect(r.manifest.files.keys, ['ok.txt']);
    expect(r.badNames, ['CON.txt', 'what?.txt']);
  }, testOn: '!windows');

  test('different capitalisation: the first is kept', () async {
    put('Mods/a.jar', '1');
    put('mods/a.jar', '2');
    final r = await scan();
    expect(r.manifest.files.keys, ['Mods/a.jar']);
    expect(r.caseDups, ['mods/a.jar']);
  }, testOn: 'linux');

  test('B-SCAN-07 folders that differ by case: the first is kept', () async {
    put('World/region/r.0.0.mca', '1');
    put('world/level.dat', '2');
    put('Plugins', 'file');
    put('plugins/x.jar', '3');
    final r = await scan();
    expect(r.manifest.files.keys, ['Plugins', 'World/region/r.0.0.mca']);
    expect(r.caseDups, ['plugins/x.jar', 'world/level.dat']);
  }, testOn: 'linux');

  test('link to a file followed, link to a folder is an error', () async {
    put('real/target.txt', 'dentro');
    Link('${root.path}/alias.txt').createSync('${root.path}/real/target.txt');
    var r = await scan();
    expect(r.manifest['alias.txt']!.h, r.manifest['real/target.txt']!.h);
    Link('${root.path}/worldlink').createSync('${root.path}/real');
    await expectLater(scan(), throwsA(isA<ScanException>()));
    // but if the linked folder is excluded, no problem
    Link('${root.path}/worldlink').deleteSync();
    Link('${root.path}/logs').createSync('${root.path}/real');
    r = await scan();
    expect(r.manifest.files.keys, contains('real/target.txt'));
  }, testOn: '!windows');

  test('execute bit', () async {
    put('run.sh', '#!/bin/sh');
    put('a.txt', 'x');
    await Process.run('chmod', ['+x', '${root.path}/run.sh']);
    final r = await scan();
    expect(r.manifest['run.sh']!.x, isTrue);
    expect(r.manifest['a.txt']!.x, isFalse);
  }, testOn: '!windows');

  test('unreadable file skipped and reported', () async {
    put('ok.txt', '1');
    final f = put('secret.dat', '2');
    await Process.run('chmod', ['000', f.path]);
    addTearDown(() => Process.runSync('chmod', ['644', f.path]));
    final r = await scan();
    expect(r.manifest.files.keys, ['ok.txt']);
    expect(r.unreadable, ['secret.dat']);
    expect(r.skipped, contains('secret.dat'));
  }, testOn: '!windows');

  group('B-SCAN-10 region file with unreliable date (Windows)', () {
    const rel = 'world/region/r.0.0.mca';
    // at the time of the test, not of the file load (on a slow runner
    // seconds pass between the two)
    int nowSec() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

    // header with a chunk saved at second [ts], then the data
    void region(int ts, int fill) {
      final b = List<int>.filled(regionHeaderBytes + 4096, fill);
      for (var i = 0; i < 4096; i++) {
        b[i] = 0;
      }
      b[0] = 0;
      b[1] = 0;
      b[2] = 2;
      b[3] = 1;
      for (var i = 4096; i < regionHeaderBytes; i++) {
        b[i] = 0;
      }
      b[4096] = ts >> 24 & 0xff;
      b[4097] = ts >> 16 & 0xff;
      b[4098] = ts >> 8 & 0xff;
      b[4099] = ts & 0xff;
      File('${root.path}/$rel')
        ..createSync(recursive: true)
        ..writeAsBytesSync(b)
        ..setLastModifiedSync(past);
    }

    Future<ScanResult> scanR({HashCache? prior, List<String>? hashed, bool snapshot = false}) =>
        scanTree(
          root.path,
          ex,
          prior: prior,
          pool: pool,
          trustRegionHeaders: snapshot,
          unreliable: isRegionFile,
          onFile: (rel, h) {
            if (h) hashed?.add(rel);
          },
        );

    test('snapshot: same header, no new hash', () async {
      region(nowSec() - 600, 7);
      final first = await scanR();
      final hashed = <String>[];
      final again = await scanR(prior: first.cache, hashed: hashed, snapshot: true);
      expect(hashed, isEmpty);
      expect(again.manifest[rel]!.h, first.manifest[rel]!.h);
      // the saved and re-read cache also keeps the header
      final dir = Directory.systemTemp.createTempSync('ms_cache');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = '${dir.path}/cache.json';
      await again.cache.save(f);
      final reloaded = HashCache.load(f);
      final third = await scanR(prior: reloaded, hashed: hashed, snapshot: true);
      expect(hashed, isEmpty);
      expect(third.manifest[rel]!.h, first.manifest[rel]!.h);
    });

    test('snapshot: a saved chunk changes the header and is rehashed', () async {
      region(nowSec() - 600, 7);
      final first = await scanR();
      region(nowSec() - 300, 8);
      final hashed = <String>[];
      final again = await scanR(prior: first.cache, hashed: hashed, snapshot: true);
      expect(hashed, [rel]);
      expect(again.manifest[rel]!.h, isNot(first.manifest[rel]!.h));
    });

    test('snapshot: a chunk from the same second as the read is rehashed', () async {
      // a chunk written "now" or later: never older than the read
      region(nowSec() + 3600, 7);
      final first = await scanR();
      final hashed = <String>[];
      await scanR(prior: first.cache, hashed: hashed, snapshot: true);
      expect(hashed, [rel]);
    });

    test('outside snapshots (server off) it is always rehashed', () async {
      region(nowSec() - 600, 7);
      final first = await scanR();
      final hashed = <String>[];
      await scanR(prior: first.cache, hashed: hashed);
      expect(hashed, [rel]);
    });
  });

  test('large file: chunks in the manifest', () async {
    final f = File('${root.path}/world/region/r.0.0.mca')..createSync(recursive: true);
    f.writeAsBytesSync(List.generate(5 << 20, (i) => (i * 31 + (i >> 9)) & 0xff));
    final r = await scan();
    final e = r.manifest['world/region/r.0.0.mca']!;
    expect(e.chunks, isNotNull);
    expect(e.size, 5 << 20);
  });

  group('atomic writes', () {
    test('writes, replaces and leaves no temporaries', () async {
      final p = '${root.path}/state.json';
      await writeAtomic(p, utf8.encode('uno'));
      await writeAtomic(p, utf8.encode('due'));
      writeAtomicSync(p, utf8.encode('tre'));
      expect(File(p).readAsStringSync(), 'tre');
      expect(root.listSync().map((e) => e.path).where((p) => p.endsWith(partSuffix)), isEmpty);
    });

    test('nonexistent folder: error and no half file', () async {
      await expectLater(writeAtomic('${root.path}/no/x', [1]), throwsA(isA<FileSystemException>()));
    });
  });
}
