// Static web UI (apps/hub_web) served from MINESYNC_WEB.
//
// At startup the whole build is held in memory with its gzip precomputed
// (on the ZeroTier network the hub speaks plain HTTP and browsers only ask
// for `br` over HTTPS: gzip is what really counts; a `<file>.br` next to a
// file is used if present). Flutter puts no hashes in file names, so the
// build id lives in the path: /b/<buildId>/<file> with immutable one-year
// caching, while index.html and the files at the root are no-cache + ETag.
// Every path without an extension outside /api/ and /dl/<file> gets
// index.html (the SPA routes).
//
// No identity is required: it is the app that shows "not recognised" from
// the 401 of GET /api/v1/hub. Requests never touch the disk, so there is no
// traversal: lookups only go through the loaded map.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// CSP of the web UI pages (the API keeps `default-src 'none'`).
const webCsp =
    "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; "
    "style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; "
    "font-src 'self'; connect-src 'self'; worker-src 'self' blob:; "
    "object-src 'none'; base-uri 'self'; form-action 'none'; "
    "frame-ancestors 'none'";

const _immutable = 'public, max-age=31536000, immutable';
const _noCache = 'no-cache';

/// MIME types by extension; text always carries `charset=utf-8`.
const webMimes = {
  'html': 'text/html; charset=utf-8',
  'js': 'text/javascript; charset=utf-8',
  'mjs': 'text/javascript; charset=utf-8',
  'css': 'text/css; charset=utf-8',
  'json': 'application/json; charset=utf-8',
  'map': 'application/json; charset=utf-8',
  'txt': 'text/plain; charset=utf-8',
  'wasm': 'application/wasm',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'svg': 'image/svg+xml; charset=utf-8',
  'ico': 'image/x-icon',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'woff': 'font/woff',
  'woff2': 'font/woff2',
  'bin': 'application/octet-stream',
  'frag': 'application/octet-stream',
};

/// Already-compressed types: gzip is pointless.
const _precompressed = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'woff', 'woff2', 'gz', 'br', 'zip'};

/// Extension of the last segment of [path] (no dot, lowercase).
String webExt(String path) {
  final base = path.substring(path.lastIndexOf('/') + 1);
  final i = base.lastIndexOf('.');
  return i <= 0 ? '' : base.substring(i + 1).toLowerCase();
}

/// A build file, with its compressed variants.
final class WebAsset {
  WebAsset._(this.path, this.bytes, this.mime, this.gzip, this.br, this.etag);

  factory WebAsset._of(String path, Uint8List bytes, {Uint8List? br}) {
    final ext = webExt(path);
    final mime = webMimes[ext] ?? 'application/octet-stream';
    Uint8List? gz;
    if (bytes.length > 256 && !_precompressed.contains(ext)) {
      final g = Uint8List.fromList(GZipCodec().encode(bytes));
      if (g.length < bytes.length) gz = g;
    }
    final h = sha256.convert(bytes).toString().substring(0, 20);
    return WebAsset._(path, bytes, mime, gz, gz == null ? null : br, '"$h"');
  }

  /// Path relative to the build root, '/' separator.
  final String path;
  final Uint8List bytes;
  final String mime;
  final Uint8List? gzip;
  final Uint8List? br;

  /// ETag of the uncompressed form; compressed forms add `-gz`/`-br`.
  final String etag;

  String _tag(String suffix) => '${etag.substring(0, etag.length - 1)}$suffix"';
}

/// What the build left out of memory, and why.
typedef WebSkipped = ({String path, String reason});

/// The hub_web build loaded in memory.
final class WebStatic {
  WebStatic._(this.dir, this.buildId, this._assets, this.index, this.skipped, this.bytes);

  /// Maximum total of uncompressed bytes kept in memory.
  static const maxTotal = 256 << 20;

  /// A single file above this size is not loaded.
  static const maxFile = 64 << 20;

  /// Loads [dir]. Throws [FileSystemException] if `index.html` is missing or
  /// the folder cannot be read, [StateError] if the build exceeds [maxTotal].
  ///
  /// Left out: hidden files (`.last_build_id`), `*.symbols` (dart2js/dart2wasm
  /// symbol names for debugging, large and never requested by the browser),
  /// `*.map` (source maps: the build uses `--no-source-maps`, if any exist
  /// anyway they are not served), `*.gz` (the hub computes gzip itself) and
  /// `.br` files (only used as variants of the file next to them). The engine
  /// variants (canvaskit, canvaskit/chromium, skwasm) are all kept: the
  /// loader picks the right one in the browser and removing one breaks a
  /// browser.
  static Future<WebStatic> load(String dir, {int total = maxTotal, int file = maxFile}) async {
    final root = Directory(dir).absolute;
    final rootPath = root.path.endsWith('/') ? root.path : '${root.path}/';
    final files = <String, Uint8List>{};
    final br = <String, Uint8List>{};
    final skipped = <WebSkipped>[];
    var sum = 0;
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final rel = e.path.substring(rootPath.length).replaceAll('\\', '/');
      final segs = rel.split('/');
      if (segs.any((s) => s.startsWith('.'))) {
        skipped.add((path: rel, reason: 'hidden'));
        continue;
      }
      final ext = webExt(rel);
      if (ext == 'symbols' || ext == 'map' || ext == 'gz') {
        skipped.add((path: rel, reason: ext));
        continue;
      }
      final len = await e.length();
      if (len > file) {
        skipped.add((path: rel, reason: 'too large'));
        continue;
      }
      sum += len;
      if (sum > total) {
        throw StateError('MINESYNC_WEB: build exceeds ${total >> 20} MiB');
      }
      final bytes = await e.readAsBytes();
      if (ext == 'br') {
        br[rel.substring(0, rel.length - 3)] = bytes;
      } else {
        files[rel] = bytes;
      }
    }
    final rawIndex = files['index.html'];
    if (rawIndex == null) {
      throw FileSystemException('index.html not found in the build', dir);
    }
    final keys = files.keys.toList()..sort();
    final buildId = computeBuildId({for (final k in keys) k: files[k]!});
    final assets = <String, WebAsset>{};
    for (final k in keys) {
      if (k == 'index.html') continue;
      assets[k] = WebAsset._of(k, files[k]!, br: br[k]);
    }
    // the build id goes into index.html; any .br no longer applies
    final index = WebAsset._of(
      'index.html',
      Uint8List.fromList(utf8.encode(utf8.decode(rawIndex).replaceAll('__BUILD__', buildId))),
    );
    return WebStatic._(root.path, buildId, assets, index, skipped, sum);
  }

  /// Build id: first 12 hex of the SHA-256 over (path, bytes) in path order.
  /// Each entry is `path\0length\0bytes`, so two different builds never give
  /// the same sequence.
  static String computeBuildId(Map<String, List<int>> files) {
    final out = _DigestSink();
    final h = sha256.startChunkedConversion(out);
    for (final k in files.keys.toList()..sort()) {
      final b = files[k]!;
      h
        ..add(utf8.encode(k))
        ..add(const [0])
        ..add(utf8.encode('${b.length}'))
        ..add(const [0])
        ..add(b);
    }
    h.close();
    return out.value.toString().substring(0, 12);
  }

  final String dir;
  final String buildId;
  final Map<String, WebAsset> _assets;
  final WebAsset index;

  /// Files left out of memory (diagnostics, GET /system).
  final List<WebSkipped> skipped;

  /// Uncompressed bytes kept in memory.
  final int bytes;

  int get fileCount => _assets.length + 1;

  WebAsset? asset(String path) => _assets[path];

  /// Serves [req] if it is a web UI path; false if it is not (API,
  /// `/dl/<file>`, methods other than GET/HEAD) and the request stays with
  /// the rest of the hub. The server has already done the Host check and set
  /// the security headers.
  Future<bool> handle(HttpRequest req) async {
    if (req.method != 'GET' && req.method != 'HEAD') return false;
    final segs = req.uri.pathSegments;
    if (segs.isNotEmpty && segs.first == 'api') return false;
    // /dl and /dl/ are the SPA's downloads page; /dl/<file> is not
    if (segs.isNotEmpty && segs.first == 'dl' && segs.length > 1 && segs[1].isNotEmpty) {
      return false;
    }
    final path = segs.join('/');
    WebAsset? a;
    var cache = _noCache;
    if (segs.length >= 3 && segs[0] == 'b') {
      a = _assets[segs.sublist(2).join('/')];
      // another build (tab open from before an update): the current file,
      // but without long caching
      if (segs[1] == buildId) cache = _immutable;
    } else if (path == 'index.html' || webExt(path).isEmpty) {
      a = index;
    } else {
      a = _assets[path];
    }
    if (a == null) return _notFound(req);
    await _send(req, a, cache);
    return true;
  }

  Future<bool> _notFound(HttpRequest req) async {
    final res = req.response
      ..statusCode = HttpStatus.notFound
      ..headers.set('Content-Security-Policy', webCsp)
      ..headers.contentType = ContentType.text
      ..write('not found\n');
    await res.close();
    return true;
  }

  Future<void> _send(HttpRequest req, WebAsset a, String cache) async {
    final res = req.response;
    final h = res.headers
      ..set('Content-Security-Policy', webCsp)
      ..set('Referrer-Policy', 'no-referrer')
      ..set(HttpHeaders.cacheControlHeader, cache)
      ..set(HttpHeaders.contentTypeHeader, a.mime);
    final compressed = a.gzip != null;
    if (compressed) h.set(HttpHeaders.varyHeader, 'Accept-Encoding');
    final enc = compressed ? _pick(req.headers.value(HttpHeaders.acceptEncodingHeader), a) : null;
    final tag = switch (enc) {
      'br' => a._tag('-br'),
      'gzip' => a._tag('-gz'),
      _ => a.etag,
    };
    h.set(HttpHeaders.etagHeader, tag);
    if (_matches(req.headers.value(HttpHeaders.ifNoneMatchHeader), a)) {
      res.statusCode = HttpStatus.notModified;
      await res.close();
      return;
    }
    final body = switch (enc) {
      'br' => a.br!,
      'gzip' => a.gzip!,
      _ => a.bytes,
    };
    if (enc != null) h.set(HttpHeaders.contentEncodingHeader, enc);
    res.contentLength = body.length;
    if (req.method != 'HEAD') res.add(body);
    await res.close();
  }

  /// The best encoding the client accepts (q > 0): br, then gzip.
  static String? _pick(String? accept, WebAsset a) {
    if (accept == null) return null;
    final ok = <String>{};
    for (final part in accept.toLowerCase().split(',')) {
      final p = part.trim().split(';');
      final name = p.first.trim();
      var q = 1.0;
      for (final x in p.skip(1)) {
        final kv = x.trim();
        if (kv.startsWith('q=')) q = double.tryParse(kv.substring(2)) ?? 0;
      }
      if (q > 0) ok.add(name);
    }
    if (a.br != null && ok.contains('br')) return 'br';
    if (a.gzip != null && (ok.contains('gzip') || ok.contains('*'))) return 'gzip';
    return null;
  }

  /// If-None-Match applies to any form of the same content.
  static bool _matches(String? inm, WebAsset a) {
    if (inm == null) return false;
    final tags = {a.etag, a._tag('-gz'), a._tag('-br')};
    for (final t in inm.split(',')) {
      var s = t.trim();
      if (s == '*') return true;
      if (s.startsWith('W/')) s = s.substring(2);
      if (tags.contains(s)) return true;
    }
    return false;
  }
}

final class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest d) => value = d;

  @override
  void close() {}
}
