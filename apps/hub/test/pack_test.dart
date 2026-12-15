// Player pack: /pack, /pack.mrpack and /pack-mods.zip built by the hub from
// the HEAD, without network.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:minesync_hub/minesync_hub.dart';
import 'package:ms_core/ms_core.dart' show sha256Hex;
import 'package:ms_modpack/ms_modpack.dart';
import 'package:test/test.dart';

import 'support.dart';

List<int> jar(String name) => utf8.encode('jar bytes of $name');

PackMod mod(
  String path, {
  PackSide side = PackSide.both,
  bool optional = false,
  PackSource source = PackSource.modrinth,
  String? id,
  bool disabled = false,
}) {
  final b = jar(path);
  final pid = id ?? 'p${path.hashCode.toUnsigned(28).toRadixString(16).padLeft(7, '0')}';
  return PackMod(
    path: path,
    name: path.split('/').last,
    sha1: crypto.sha1.convert(b).toString(),
    sha512: crypto.sha512.convert(b).toString(),
    size: b.length,
    side: side,
    optional: optional,
    source: source,
    disabled: disabled,
    projectId: source == PackSource.modrinth ? pid : null,
    versionId: source == PackSource.modrinth ? 'v0000001' : null,
    downloads: source == PackSource.modrinth
        ? ['https://cdn.modrinth.com/data/$pid/versions/v0000001/${path.split('/').last}']
        : const [],
    curseforge: source == PackSource.curseforge
        ? const CurseForgeRef(pageUrl: 'https://www.curseforge.com/minecraft/mc-mods/towers')
        : null,
  );
}

void main() {
  late TestHub t;
  late String space;

  setUp(() async {
    t = await TestHub.start();
    space = await t.createSpace('Survival');
  });
  tearDown(() => t.close());

  final pack = Pack(
    mcVersion: '1.21.1',
    loader: Loader.fabric,
    loaderVersion: '0.16.14',
    shared: ['config/**'],
    mods: [
      mod('mods/create.jar'),
      mod('mods/sodium.jar', side: PackSide.client),
      mod('mods/iris.jar', side: PackSide.client, optional: true),
      mod('mods/chunky.jar', side: PackSide.server),
      mod('mods/minimap.jar', side: PackSide.client, disabled: true),
      mod('mods/tweaks.jar', source: PackSource.manual),
      mod('mods/towers.jar', source: PackSource.curseforge),
    ],
  );

  Map<String, List<int>> serverFiles() => {
    'minesync-pack.json': pack.encodeBytes(),
    'server.properties': bytes('motd=hi'),
    'config/create.toml': bytes('a=1'),
    'mods/create.jar': jar('mods/create.jar'),
    'mods/chunky.jar': jar('mods/chunky.jar'),
    'mods/tweaks.jar': jar('mods/tweaks.jar'),
    'mods/towers.jar': jar('mods/towers.jar'),
    'client-overrides/mods/sodium.jar': jar('mods/sodium.jar'),
    'client-overrides/mods/iris.jar': jar('mods/iris.jar'),
    'client-overrides/mods/minimap.jar.disabled': jar('mods/minimap.jar'),
    'client-overrides/options.txt': bytes('fov=90'),
  };

  test('space without HEAD, without pack, invalid pack: nothing to download', () async {
    var r = await t.get('/spaces/$space/pack');
    expect(r.status, 200);
    expect(r.obj, {'n': 0, 'available': false});
    expect((await t.get('/spaces/$space/pack.mrpack')).code, 'not_found');
    expect((await t.get('/spaces/nope/pack')).status, 404);

    await t.push(space, {'server.properties': bytes('motd=vanilla')});
    r = await t.get('/spaces/$space/pack');
    expect(r.obj, {'n': 1, 'available': false});

    await t.push(space, {'minesync-pack.json': bytes('{"format": 99}')});
    expect(ClientPack.fromJson((await t.get('/spaces/$space/pack')).json).available, isFalse);
  });

  test('summary: counts, missing, names and exact sizes', () async {
    await t.push(space, serverFiles());
    final r = await t.get('/spaces/$space/pack');
    expect(r.status, 200);
    final s = ClientPack.fromJson(r.json);
    expect(s.available, isTrue);
    expect(s.n, 1);
    expect((s.mcVersion, s.loader, s.loaderVersion), ('1.21.1', Loader.fabric, '0.16.14'));
    expect(
      (s.mods, s.required, s.optional, s.serverOnly, s.manual, s.disabled),
      (7, 4, 1, 1, 1, 1),
    );
    expect(s.missing.single.file, 'towers.jar');
    expect(s.missing.single.pageUrl, contains('curseforge.com'));
    expect(s.fileName, 'Survival-1.mrpack');
    expect(s.modsZipName, 'Survival-1-mods.zip');

    final mr = await t.get('/spaces/$space/pack.mrpack');
    expect(mr.status, 200);
    expect(mr.headers.contentType!.mimeType, 'application/x-modrinth-modpack+zip');
    expect(mr.headers.value('content-disposition'), 'attachment; filename="Survival-1.mrpack"');
    expect(mr.bytes.length, s.size);
    final mz = await t.get('/spaces/$space/pack-mods.zip');
    expect(mz.bytes.length, s.modsZipSize);
  });

  test('.mrpack: index by URL, overrides from blobs, re-imports', () async {
    await t.push(space, serverFiles());
    final mr = await t.get('/spaces/$space/pack.mrpack');
    final imp = readMrpack(mr.bytes);
    expect(imp.index.versionId, '1');
    expect(imp.index.name, 'Survival');
    expect(imp.index.dependencies, {'minecraft': '1.21.1', 'fabric-loader': '0.16.14'});
    expect([
      for (final f in imp.index.files) f.path,
    ], unorderedEquals(['mods/create.jar', 'mods/sodium.jar', 'mods/iris.jar']));
    expect(
      imp.index.files.firstWhere((f) => f.path == 'mods/iris.jar').env!.client,
      MrEnv.optional,
    );
    final files = {for (final f in imp.files) f.path: utf8.decode(f.bytes)};
    expect(files['config/create.toml'], 'a=1');
    expect(files['mods/tweaks.jar'], 'jar bytes of mods/tweaks.jar');
    expect(files['client-overrides/options.txt'], 'fov=90');
    expect(files.containsKey('server.properties'), isFalse);
    expect(
      files.keys.any((k) => k.contains('towers') || k.contains('chunky') || k.contains('minimap')),
      isFalse,
    );
    // the same ETag gives 304
    final etag = mr.headers.value('etag')!;
    final again = await t.req(
      'GET',
      '/spaces/$space/pack.mrpack',
      headers: {'If-None-Match': etag},
    );
    expect(again.status, HttpStatus.notModified);
  });

  test(
    'pack-mods.zip: only the mods for players that are present, never forbidden CurseForge ones',
    () async {
      await t.push(space, serverFiles());
      final r = await t.get('/spaces/$space/pack-mods.zip');
      expect(r.status, 200);
      final z = ZipDecoder().decodeBytes(r.bytes);
      expect(
        [for (final f in z.files) f.name],
        ['mods/create.jar', 'mods/iris.jar', 'mods/sodium.jar', 'mods/tweaks.jar'],
      );
      expect(utf8.decode(z.findFile('mods/sodium.jar')!.content), 'jar bytes of mods/sodium.jar');
    },
  );

  test('a new generation changes the pack; the old one stays in history', () async {
    await t.push(space, serverFiles());
    final first = ClientPack.fromJson((await t.get('/spaces/$space/pack')).json);
    final smaller = pack.withoutKeys([pack.byPath('mods/create.jar')!.key]);
    await t.push(space, {...serverFiles(), 'minesync-pack.json': smaller.encodeBytes()});
    final second = ClientPack.fromJson((await t.get('/spaces/$space/pack')).json);
    expect(second.n, 2);
    expect(second.mods, first.mods - 1);
    expect(second.fileName, 'Survival-2.mrpack');
  });

  test('missing blob: 409 blobs_missing instead of a truncated file', () async {
    await t.push(space, serverFiles());
    final h = crypto.sha256.convert(jar('mods/tweaks.jar')).toString();
    await File(t.hub.store.blobs.pathOf(h)).delete();
    final r = await t.get('/spaces/$space/pack.mrpack');
    expect(r.status, 409);
    expect(r.code, 'blobs_missing');
  });

  test('a deleted space leaves the plan cache', () async {
    expect((await t.push(space, serverFiles())).status, 200);
    expect((await t.get('/spaces/$space/pack')).status, 200);
    expect(t.hub.packs.cachedPlans, 1);
    expect(
      (await t.req('DELETE', '/spaces/$space/lock', as: 'carol', body: {'force': true})).status,
      200,
    );
    expect((await t.req('DELETE', '/spaces/$space', as: 'carol')).status, 200);
    expect(t.hub.packs.cachedPlans, 0);
  });

  test('a stalled pack download is closed and its blobs go back to the GC', () async {
    final h = await TestHub.start(
      config: (data) => HubConfig(
        dataDir: data,
        address: InternetAddress.loopbackIPv4,
        port: 0,
        admins: const ['carol'],
        exportIdle: const Duration(milliseconds: 200),
      ),
      // whole 4 MiB blobs keep the write on one file when the client stops
      options: const StoreOptions(maintenanceDelay: Duration(days: 1), blobMax: 1 << 30),
    );
    addTearDown(h.close);
    final sp = await h.createSpace('Big');
    // more than the kernel buffers on loopback, so the write stalls
    final big = {for (var i = 0; i < 12; i++) 'client-overrides/big$i.bin': noise(4 << 20, i)};
    expect((await h.push(sp, {...serverFiles(), ...big})).status, 200);
    final s = await Socket.connect(
      InternetAddress.loopbackIPv4,
      h.hub.port,
      sourceAddress: InternetAddress(ipOf['alice']!),
    );
    addTearDown(s.destroy);
    var got = 0;
    final closed = Completer<void>();
    final sub = s.listen((c) => got += c.length, onDone: closed.complete, onError: (_) {});
    s.write('GET /api/v1/spaces/$sp/pack.mrpack HTTP/1.1\r\nHost: 127.0.0.1:${h.hub.port}\r\n\r\n');
    while (got == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    sub.pause();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(h.logs.any((l) => l.contains('stalled')), isTrue, reason: '${h.logs}');
    // a new HEAD without the big files, the old generation deleted: the GC
    // can free them only if the download let go of its lease
    final next = await h.push(
      sp,
      serverFiles(),
      as: 'carol',
      token: h.tokens['$sp/alice'],
      confirmMassDelete: true,
    );
    expect(next.status, 200, reason: '$next');
    final del = await h.req('DELETE', '/spaces/$sp/generations/1', as: 'carol');
    expect(del.status, 200, reason: '$del');
    await h.store.maintenance();
    for (final b in big.values) {
      expect(h.store.blobs.has(sha256Hex(Uint8List.fromList(b))), isFalse);
    }
    sub.resume();
    await closed.future.timeout(const Duration(seconds: 10));
    expect(got, lessThan(48 << 20));
  });
}
