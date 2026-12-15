// Player pack: the hub builds it on the fly from the HEAD, starting from
// minesync-pack.json and the generation's files, without network (the
// download URLs are in the pack file). Three routes:
//   GET /spaces/{id}/pack          -> ClientPack summary
//   GET /spaces/{id}/pack.mrpack   -> the .mrpack, streamed
//   GET /spaces/{id}/pack-mods.zip -> only the mods for players, streamed
// A generation is immutable: the plan is kept per (space, digest).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_protocol/ms_protocol.dart';

import '../members.dart';
import '../store.dart';
import '../zip.dart';
import 'blob_source.dart';

/// Cap on the pack file read from the HEAD.
const int packFileMax = 4 << 20;

/// MIME type of `.mrpack` files (Modrinth's).
const String mrpackMime = 'application/x-modrinth-modpack+zip';

final class _Built {
  _Built({
    required this.n,
    required this.digest,
    required this.ts,
    required this.summary,
    this.mrpack,
    this.modsZip,
    this.fileName,
    this.modsZipName,
  });

  final int n;
  final String digest;
  final int ts;
  final ClientPack summary;
  final List<ZipItem>? mrpack;
  final List<ZipItem>? modsZip;
  final String? fileName;
  final String? modsZipName;
}

/// The routes of the player pack.
final class PackRoutes {
  PackRoutes(
    this._store, {
    void Function(String)? log,
    this.cacheEntries = 16,
    this.idle = const Duration(minutes: 2),
  }) : _log = log ?? ((m) => stderr.writeln(m));

  final HubStore _store;
  final void Function(String) _log;
  final int cacheEntries;

  /// How long a download may stand still (the client stops reading) before
  /// the connection is closed and its blobs go back to the GC, like the ZIP
  /// export (HubConfig.exportIdle).
  final Duration idle;
  final _lru = <String, _Built>{};

  /// Handles the routes; false if [segs] (after /api/v1) are not its own.
  Future<bool> handle(HttpRequest req, Identity who, bool admin, List<String> segs) async {
    if (req.method != 'GET' || segs.length != 3 || segs[0] != 'spaces') return false;
    final id = segs[1];
    switch (segs[2]) {
      case 'pack':
        final b = await _build(id);
        final res = req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(b.summary.toJson()));
        await res.close();
      case 'pack.mrpack':
        final b = await _build(id);
        if (b.mrpack == null) throw const ApiError(ErrorCode.notFound, 'no player pack');
        await _zip(req, b, b.mrpack!, b.fileName!, mrpackMime);
      case 'pack-mods.zip':
        final b = await _build(id);
        if (b.modsZip == null) throw const ApiError(ErrorCode.notFound, 'no player mods');
        await _zip(req, b, b.modsZip!, b.modsZipName!, 'application/zip');
      default:
        return false;
    }
    return true;
  }

  /// Plans in the cache (tests and diagnostics).
  int get cachedPlans => _lru.length;

  /// Forgets a space (deleted): wired to the space.delete event.
  void forget(String space) => _lru.removeWhere((k, _) => k.startsWith('$space/'));

  Future<_Built> _build(String id) async {
    final g = await _store.generation(id, null);
    final key = '$id/${g.digest}';
    final hit = _lru.remove(key);
    if (hit != null) return _lru[key] = hit;
    final b = await _compute(id, g);
    _lru[key] = b;
    while (_lru.length > cacheEntries) {
      _lru.remove(_lru.keys.first);
    }
    return b;
  }

  Future<_Built> _compute(String id, Generation g) async {
    final none = _Built(
      n: g.n,
      digest: g.digest,
      ts: g.summary.ts,
      summary: ClientPack(n: g.n, available: false),
    );
    if (g.n == 0) return none;
    final m = g.manifest;
    final entry = m[packFileName];
    if (entry == null) return none;
    final bytes = await readManifestFile(_store.blobs, entry, max: packFileMax);
    if (bytes == null) {
      _log('hub: $id #${g.n}: $packFileName unreadable or too large');
      return none;
    }
    final Pack pack;
    try {
      pack = Pack.decode(utf8.decode(bytes, allowMalformed: false));
    } on FormatException catch (e) {
      _log('hub: $id #${g.n}: $packFileName invalid: ${e.message}');
      return none;
    }
    final spaceName = _store.summary(id).name;
    final base = '${_safeName(pack.name ?? spaceName)}-${g.n}';
    final plan = planClientPack(
      pack,
      m.files.keys,
      versionId: '${g.n}',
      name: pack.name ?? spaceName,
    );
    final index = ZipItem.bytes(name: mrpackIndexName, data: plan.index.encode());
    ZipItem item(PackZipEntry e) {
      final f = m[e.serverPath]!;
      return ZipItem(name: e.zipPath, size: f.size, blobs: f.blobs.toList());
    }

    final mrpack = [index, for (final e in plan.overrides) item(e)];
    final mods = [for (final e in plan.modsZip) item(e)];
    final time = DateTime.fromMillisecondsSinceEpoch(g.summary.ts);
    final mrLen = ZipPlan(mrpack, time: time).length;
    final modsLen = mods.isEmpty ? null : ZipPlan(mods, time: time).length;
    return _Built(
      n: g.n,
      digest: g.digest,
      ts: g.summary.ts,
      summary: plan.summary(
        n: g.n,
        fileName: '$base.mrpack',
        size: mrLen,
        modsZipName: mods.isEmpty ? null : '$base-mods.zip',
        modsZipSize: modsLen,
      ),
      mrpack: mrpack,
      modsZip: mods.isEmpty ? null : mods,
      fileName: '$base.mrpack',
      modsZipName: mods.isEmpty ? null : '$base-mods.zip',
    );
  }

  Future<void> _zip(
    HttpRequest req,
    _Built b,
    List<ZipItem> items,
    String fileName,
    String mime,
  ) async {
    final need = {for (final i in items) ...i.blobs};
    final release = _store.leaseBlobs(need);
    Timer? watch;
    try {
      final missing = [
        for (final h in need)
          if (!_store.blobs.has(h)) h,
      ];
      if (missing.isNotEmpty) {
        throw ApiError(
          ErrorCode.blobsMissing,
          'generation ${b.n}: ${missing.length} blobs are missing',
          details: {'missing': missing.take(1000).toList()},
        );
      }
      final plan = ZipPlan(items, time: DateTime.fromMillisecondsSinceEpoch(b.ts));
      final res = req.response;
      // same digest and same file = same bytes
      final etag = '"${b.digest}-${items.length}-${plan.length}"';
      res.headers
        ..set(HttpHeaders.etagHeader, etag)
        ..set(HttpHeaders.cacheControlHeader, 'private, no-cache');
      final inm = req.headers.value(HttpHeaders.ifNoneMatchHeader);
      if (inm != null && inm.split(',').map((s) => s.trim()).contains(etag)) {
        res.statusCode = HttpStatus.notModified;
        await res.close();
        return;
      }
      res
        ..statusCode = 200
        ..persistentConnection = false
        ..headers.contentType = ContentType.parse(mime)
        ..headers.set('Content-Disposition', 'attachment; filename="$fileName"')
        ..contentLength = plan.length;
      // The body goes straight onto the socket: an HTTP response has no
      // timeout of its own, so a client that stops reading would hold the
      // lease, and keep its blobs from the GC, for as long as the
      // connection lives. A watchdog closes it after [idle] without progress.
      final socket = await res.detachSocket();
      var moved = true;
      watch = Timer.periodic(idle, (_) {
        if (!moved) {
          _log('hub: pack $fileName stalled for ${idle.inSeconds} s, closed');
          socket.destroy();
        }
        moved = false;
      });
      try {
        await plan.write(socket, _store.blobs.openRaw, progress: () => moved = true);
        await socket.close();
      } catch (e) {
        // headers already sent: the response stays short (Content-Length
        // tells the client it is incomplete)
        _log('hub: pack $fileName interrupted: $e');
      } finally {
        socket.destroy();
      }
    } finally {
      watch?.cancel();
      release();
    }
  }
}

/// Safe file name for Content-Disposition: letters, digits, `.`, `_`, `-`
/// and spaces; the rest becomes `_`.
String _safeName(String s) {
  final t = s.replaceAll(RegExp(r'[^A-Za-z0-9 ._-]'), '_').trim();
  return t.isEmpty ? 'pack' : (t.length > 60 ? t.substring(0, 60) : t);
}
