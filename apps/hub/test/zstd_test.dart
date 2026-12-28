// Blobs uploaded as zstd (from 0.1.8): stored as the client's frame, served
// as it is to clients that accept zstd and decoded for everything else
// (old clients, ranges, ZIP export, the world map), and handled by the GC.
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:minesync_hub/minesync_hub.dart';
import 'package:minesync_hub/src/meta/blob_source.dart';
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

  String hashOf(List<int> b) => sha256Hex(Uint8List.fromList(b));
  final text = bytes('blocks and scores ' * 5000);

  Future<(String, String)> beginOne(List<int> content) async {
    final tok = await t.lock(space);
    final h = await t.head(space);
    final r = await t.req(
      'POST',
      '/spaces/$space/pushes',
      body: PushBegin(
        parent: h.n,
        parentDigest: h.digest,
        lockToken: tok,
        manifest: manifestOf({'a.dat': content}),
      ).toJson(),
    );
    expect(r.status, 201, reason: '$r');
    expect(r.obj['encodings'], ['zstd', 'gzip']);
    return (r.obj['pushId']! as String, hashOf(content));
  }

  Future<Res> putZstd(String id, String h, List<int> body) =>
      t.req('PUT', '/pushes/$id/blobs/$h', raw: body, headers: const {'Content-Encoding': 'zstd'});

  Future<(HttpClientResponse, Uint8List)> get(String h, {String? enc, String? range}) async {
    final http = HttpClient()..autoUncompress = false;
    addTearDown(() => http.close(force: true));
    final r = await http.getUrl(t.uri('/blobs/$h'));
    r.headers.removeAll(HttpHeaders.acceptEncodingHeader);
    if (enc != null) r.headers.set(HttpHeaders.acceptEncodingHeader, enc);
    if (range != null) r.headers.set(HttpHeaders.rangeHeader, range);
    final res = await r.close();
    final bb = BytesBuilder(copy: false);
    await for (final c in res) {
      bb.add(c);
    }
    return (res, bb.takeBytes());
  }

  test('a zstd upload is checked and stored as the frame, only once', () async {
    final (id, h) = await beginOne(text);
    final z = zstdEncode(Uint8List.fromList(text));
    final r = await putZstd(id, h, z);
    expect(r.status, 201, reason: '$r');
    final blobs = t.store.blobs;
    expect(File(blobs.pathOf(h)).existsSync(), isFalse);
    expect(File(blobs.zstPathOf(h)).readAsBytesSync(), z);
    expect(blobs.has(h), isTrue);
    expect(blobs.hasSized(h, text.length), isTrue);
    expect(blobs.hasSized(h, text.length + 1), isFalse);
    expect(blobs.storedLength(h), z.length);
    expect(await blobs.list(), {h});
    // the same blob again: nothing written
    expect((await putZstd(id, h, z)).status, 200);
    expect((await t.req('POST', '/pushes/$id/commit')).status, 200);
  });

  test('a zstd body that is not the blob: bad_hash or too_large, nothing left', () async {
    final (id, h) = await beginOne(text);
    final blobs = t.store.blobs;
    Future<void> refused(List<int> body, String code) async {
      final r = await putZstd(id, h, body);
      expect(r.code, code, reason: '$r');
      expect(blobs.has(h), isFalse);
      expect(Directory('${t.data}/tmp').listSync(), isEmpty);
    }

    // not a frame
    await refused(bytes('not zstd at all'), 'bad_hash');
    // another content of the same size
    final other = Uint8List.fromList(text)..[0] ^= 1;
    await refused(zstdEncode(other), 'bad_hash');
    // another size
    await refused(zstdEncode(Uint8List.fromList(text.sublist(1))), 'bad_hash');
    // a frame that expands far beyond the declared size
    await refused(zstdEncode(Uint8List(2 << 20)), 'bad_hash');
    // a body larger than any frame of the blob could be
    await refused(Uint8List(text.length + 2048), 'too_large');
  });

  test('a stored frame goes out as it is to whoever accepts zstd, decoded otherwise', () async {
    expect((await t.push(space, {'a.dat': text}, zstd: true)).status, 200);
    final h = hashOf(text);
    final stored = File(t.store.blobs.zstPathOf(h)).readAsBytesSync();

    final (z, zBody) = await get(h, enc: 'zstd, gzip');
    expect(z.headers.value(HttpHeaders.contentEncodingHeader), 'zstd');
    expect(zBody, stored);

    // a client before 0.1.8 asks for gzip
    final (g, gBody) = await get(h, enc: 'gzip');
    expect(g.headers.value(HttpHeaders.contentEncodingHeader), 'gzip');
    expect(gzip.decode(gBody), text);

    final (plain, plainBody) = await get(h);
    expect(plain.headers.value(HttpHeaders.contentEncodingHeader), isNull);
    expect(plainBody, text);

    // a range is in blob bytes, never compressed
    final (part, partBody) = await get(h, enc: 'zstd', range: 'bytes=10-19');
    expect(part.statusCode, 206);
    expect(part.headers.value(HttpHeaders.contentEncodingHeader), isNull);
    expect(part.headers.value(HttpHeaders.contentRangeHeader), 'bytes 10-19/${text.length}');
    expect(partBody, text.sublist(10, 20));
  });

  test('a blob stored raw (before 0.1.8) goes out as zstd to new clients', () async {
    expect((await t.push(space, {'a.dat': text})).status, 200);
    final h = hashOf(text);
    expect(File(t.store.blobs.pathOf(h)).existsSync(), isTrue);
    final (z, zBody) = await get(h, enc: 'zstd, gzip');
    expect(z.headers.value(HttpHeaders.contentEncodingHeader), 'zstd');
    expect(zstdDecode(zBody, text.length), text);
  });

  test('the real engine downloads a zstd blob from the hub', () async {
    final dir = Directory.systemTemp.createTempSync('ms_zstd');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect((await t.push(space, {'a.dat': text, 'b.dat': bytes('small')}, zstd: true)).status, 200);
    final client = HubClient(Uri.parse('http://127.0.0.1:${t.hub.port}/'));
    addTearDown(() => client.close(force: true));
    await SyncEngine(client, space, '${dir.path}/b').pull();
    expect(File('${dir.path}/b/a.dat').readAsBytesSync(), text);
    expect(File('${dir.path}/b/b.dat').readAsBytesSync(), bytes('small'));
  });

  test('the ZIP export decodes zstd blobs, also among chunks of one file', () async {
    final c1 = Uint8List.fromList(bytes('first chunk ' * 3000));
    final c2 = Uint8List.fromList(bytes('second chunk ' * 3000));
    final whole = Uint8List.fromList([...c1, ...c2]);
    final tok = await t.lock(space);
    final h = await t.head(space);
    final m = Manifest({
      'world/r.mca': FileEntry(
        size: whole.length,
        h: hashOf(whole),
        chunks: [Chunk(hashOf(c1), c1.length), Chunk(hashOf(c2), c2.length)],
      ),
    });
    final b = await t.req(
      'POST',
      '/spaces/$space/pushes',
      body: PushBegin(parent: h.n, parentDigest: h.digest, lockToken: tok, manifest: m).toJson(),
    );
    final pid = b.obj['pushId']! as String;
    // one chunk raw (an old client), one as zstd
    expect((await t.req('PUT', '/pushes/$pid/blobs/${hashOf(c1)}', raw: c1)).status, 201);
    expect((await putZstd(pid, hashOf(c2), zstdEncode(c2))).status, 201);
    expect((await t.req('POST', '/pushes/$pid/commit')).status, 200);
    final r = await t.get('/spaces/$space/generations/1/zip');
    expect(r.status, 200);
    final z = ZipDecoder().decodeBytes(r.bytes, verify: true);
    expect(z.findFile('world/r.mca')!.content, whole);

    // the world map reads the same file piece by piece across both forms
    final src = ManifestFileSource(t.store.blobs, m.files['world/r.mca']!);
    final from = c1.length - 5;
    expect(await src.read(from, 10), whole.sublist(from, from + 10));
    expect(await src.read(c1.length + 7, 3), c2.sublist(7, 10));
  });

  test('the GC deletes an unreferenced zstd blob and counts the bytes it took', () async {
    expect((await t.push(space, {'keep.dat': bytes('kept')})).status, 200);
    final h = hashOf(text);
    await t.store.blobs.putZstd(h, text.length, Stream.value(zstdEncode(Uint8List.fromList(text))));
    final len = t.store.blobs.storedLength(h);
    expect(len, lessThan(text.length ~/ 10));
    final rep = await t.store.maintenance();
    expect(rep.error, isNull);
    expect(rep.blobsDeleted, 1);
    expect(rep.bytesFreed, len);
    expect(t.store.blobs.has(h), isFalse);
    expect(t.store.blobs.has(hashOf(bytes('kept'))), isTrue);
  });
}
