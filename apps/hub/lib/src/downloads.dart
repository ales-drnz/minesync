// Desktop app downloads and automatic-update files, from MINESYNC_DL.
//
//   <dl>/<file>                            installers and packages (listed)
//   <dl>/SHA256SUMS, SHA256SUMS.sig        sums and their signature (unlisted)
//   <dl>/update/<platform>/manifest.json   as apps/launcher reads them
//   <dl>/update/<platform>/manifest.json.sig   (UpdateHub, base <hub>/dl/)
//   <dl>/update/<platform>/<archive.name>
//
// Outside /api/v1 but with the same guards (Host and headers are set by the
// server, the identity is asked for here: 401 without); GET/HEAD only, Range
// supported. Only names `[A-Za-z0-9._+-]+` without a leading dot are served,
// regular files whose real path stays inside the folder: everything else is
// 404.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ms_protocol/ms_protocol.dart';

final _name = RegExp(r'^[A-Za-z0-9._+-]+$');

/// Servable name: a single path part, no hidden files nor `..`.
bool dlNameOk(String s) => s.isNotEmpty && !s.startsWith('.') && _name.hasMatch(s);

/// System from the file name, or null if the file is not a package to
/// list.
DlOs? dlOsOf(String name) {
  final n = name.toLowerCase();
  // the CLI archives are not the app: the downloads page ignores them
  // (they stay in the GitHub release)
  if (n.contains('-cli.')) return null;
  if (n.endsWith('.exe') || n.endsWith('.msi')) return DlOs.windows;
  if (n.endsWith('.dmg') || n.endsWith('.pkg')) return DlOs.macos;
  if (n.endsWith('.appimage') ||
      n.endsWith('.deb') ||
      n.endsWith('.rpm') ||
      n.endsWith('.tar.gz')) {
    if (n.contains('-macos-')) return DlOs.macos;
    if (n.contains('-windows-')) return DlOs.windows;
    return DlOs.linux;
  }
  return null;
}

final _x64 = RegExp(r'(?<![a-z0-9])(x86_64|x86-64|x64|amd64)(?![a-z0-9])');
final _arm64 = RegExp(r'(?<![a-z0-9])(arm64|aarch64)(?![a-z0-9])');
final _universal = RegExp(r'(?<![a-z0-9])universal(?![a-z0-9])');

/// `x64`, `arm64`, `universal` from the name, or null.
String? dlArchOf(String name) {
  final n = name.toLowerCase();
  if (_universal.hasMatch(n)) return 'universal';
  if (_arm64.hasMatch(n)) return 'arm64';
  if (_x64.hasMatch(n)) return 'x64';
  return null;
}

final _version = RegExp(
  r'(?<![0-9.])v?(\d+\.\d+\.\d+(?:-(?:alpha|beta|rc|pre|dev)(?:\.?\d+)?)?)(?![0-9])',
  caseSensitive: false,
);

/// Version `x.y.z` (with an optional `-rc.1` and the like) from the name, or
/// null.
String? dlVersionOf(String name) => _version.firstMatch(name)?.group(1);

/// The `<hex>  <name>` (or `<hex> *<name>`) lines of SHA256SUMS.
Map<String, String> parseSha256Sums(String text) {
  final out = <String, String>{};
  final line = RegExp(r'^([0-9a-fA-F]{64}) [ *]?(\S.*)$');
  for (final l in const LineSplitter().convert(text)) {
    final m = line.firstMatch(l.trim());
    if (m != null) out[m[2]!.trim()] = m[1]!.toLowerCase();
  }
  return out;
}

/// The downloads and the automatic update; [dir] null = no /dl.
final class Downloads {
  Downloads(this.dir);

  /// MINESYNC_DL, or null.
  final String? dir;

  static const _maxManifest = 1 << 20;
  static const _maxSums = 1 << 20;

  /// The folder in real form (symlinks resolved), or null if missing.
  Future<String?> _root() async {
    final d = dir;
    if (d == null) return null;
    try {
      return await Directory(d).resolveSymbolicLinks();
    } on FileSystemException {
      return null;
    }
  }

  /// The file [rel] (relative, '/'), only if it is a regular file and its
  /// real path is inside [root].
  static Future<File?> _safe(String root, String rel) async {
    final p = '$root/$rel';
    try {
      if (await FileSystemEntity.type(p) != FileSystemEntityType.file) return null;
      final real = await File(p).resolveSymbolicLinks();
      if (!real.startsWith('$root/')) return null;
      return File(real);
    } on FileSystemException {
      return null;
    }
  }

  static Future<String?> _readText(File f, int limit) async {
    try {
      if (await f.length() > limit) return null;
      return utf8.decode(await f.readAsBytes(), allowMalformed: true);
    } on FileSystemException {
      return null;
    }
  }

  /// `GET /api/v1/dl` (B-DL-01): the packages at the top of the folder,
  /// sorted by system and name, with the sums from SHA256SUMS and the
  /// platforms in update/.
  Future<DlListing> listing() async {
    final root = await _root();
    if (root == null) return const DlListing(files: []);
    final sumsFile = await _safe(root, 'SHA256SUMS');
    final sums = sumsFile == null
        ? const <String, String>{}
        : parseSha256Sums(await _readText(sumsFile, _maxSums) ?? '');
    final files = <DlFile>[];
    try {
      await for (final e in Directory(root).list(followLinks: false)) {
        final name = e.path.substring(root.length + 1);
        if (!dlNameOk(name)) continue;
        final os = dlOsOf(name);
        if (os == null) continue;
        final f = await _safe(root, name);
        if (f == null) continue;
        files.add(
          DlFile(
            name: name,
            os: os,
            size: await f.length(),
            arch: dlArchOf(name),
            version: dlVersionOf(name),
            sha256: sums[name],
          ),
        );
      }
    } on FileSystemException {
      // folder vanished midway: list what is there
    }
    files.sort((a, b) {
      final c = a.os.index.compareTo(b.os.index);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    return DlListing(
      files: files,
      updates: await _updates(root),
      signedSums: await _safe(root, 'SHA256SUMS.sig') != null,
    );
  }

  /// Platforms with the automatic update published (for GET /system).
  Future<List<UpdateChannel>> updates() async {
    final root = await _root();
    return root == null ? const [] : _updates(root);
  }

  Future<List<UpdateChannel>> _updates(String root) async {
    final out = <UpdateChannel>[];
    final up = Directory('$root/update');
    try {
      if (!await up.exists()) return out;
      await for (final e in up.list(followLinks: false)) {
        final platform = e.path.substring(up.path.length + 1);
        if (!dlNameOk(platform)) continue;
        final m = await _safe(root, 'update/$platform/manifest.json');
        if (m == null) continue;
        final text = await _readText(m, _maxManifest);
        if (text == null) continue;
        final String version;
        try {
          final j = jsonDecode(text);
          if (j is! Map<String, Object?> || j['version'] is! String) continue;
          version = j['version']! as String;
        } on FormatException {
          continue;
        }
        out.add(
          UpdateChannel(
            platform: platform,
            version: version,
            signed: await _safe(root, 'update/$platform/manifest.json.sig') != null,
          ),
        );
      }
    } on FileSystemException {
      // as above
    }
    out.sort((a, b) => a.platform.compareTo(b.platform));
    return out;
  }

  /// Serves `/dl/<file>` and `/dl/update/<platform>/<name>`. False for `/dl`
  /// and `/dl/` (the SPA page) and for paths outside /dl; throws
  /// [ApiError] `unauthenticated` if [identify] does not recognize the caller
  /// and `not_found` for everything that is not served.
  Future<bool> handle(HttpRequest req, Future<Object?> Function() identify) async {
    final segs = req.uri.pathSegments;
    if (segs.isEmpty || segs.first != 'dl') return false;
    if (segs.length == 1 || (segs.length == 2 && segs[1].isEmpty)) return false;
    if (await identify() == null) {
      throw const ApiError(
        ErrorCode.unauthenticated,
        'this device is not a member of the private network: join the network to use the hub',
      );
    }
    if (req.method != 'GET' && req.method != 'HEAD') {
      throw const ApiError(ErrorCode.notFound, 'no such download');
    }
    final root = await _root();
    if (root == null) throw const ApiError(ErrorCode.notFound, 'no downloads on this hub');
    final rest = segs.sublist(1);
    if (!rest.every(dlNameOk)) throw const ApiError(ErrorCode.notFound, 'no such download');
    final String rel;
    final String type;
    String? attachment;
    switch (rest) {
      case [final name] when name == 'SHA256SUMS' || name == 'SHA256SUMS.sig':
        rel = name;
        type = 'text/plain; charset=utf-8';
      case [final name] when dlOsOf(name) != null:
        rel = name;
        type = 'application/octet-stream';
        attachment = name;
      case ['update', final platform, final name]:
        rel = 'update/$platform/$name';
        type = switch (name) {
          'manifest.json' => 'application/json; charset=utf-8',
          'manifest.json.sig' => 'text/plain; charset=utf-8',
          _ when name.endsWith('.tar.gz') || name.endsWith('.tgz') => 'application/gzip',
          _ => 'application/octet-stream',
        };
      default:
        throw const ApiError(ErrorCode.notFound, 'no such download');
    }
    final f = await _safe(root, rel);
    if (f == null) throw const ApiError(ErrorCode.notFound, 'no such download');
    await serveFile(req, f, type: type, attachment: attachment);
    return true;
  }
}

/// Sends [f] with `Cache-Control: no-cache`, ETag (size and date),
/// If-None-Match -> 304 and `Range` -> 206/416.
Future<void> serveFile(HttpRequest req, File f, {required String type, String? attachment}) async {
  final res = req.response;
  final stat = await f.stat();
  final len = stat.size;
  final etag =
      '"${len.toRadixString(16)}-${stat.modified.microsecondsSinceEpoch.toRadixString(16)}"';
  res.headers
    ..set(HttpHeaders.cacheControlHeader, 'no-cache')
    ..set(HttpHeaders.etagHeader, etag)
    ..set(HttpHeaders.acceptRangesHeader, 'bytes')
    ..set(HttpHeaders.contentTypeHeader, type);
  if (attachment != null) {
    res.headers.set('Content-Disposition', 'attachment; filename="$attachment"');
  }
  final inm = req.headers.value(HttpHeaders.ifNoneMatchHeader);
  if (inm != null && inm.split(',').any((t) => t.trim() == etag || t.trim() == '*')) {
    res.statusCode = HttpStatus.notModified;
    return res.close();
  }
  var start = 0, end = len - 1; // inclusive bounds
  final range = req.headers.value(HttpHeaders.rangeHeader);
  final ifRange = req.headers.value('If-Range');
  if (range != null && (ifRange == null || ifRange.trim() == etag)) {
    final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range.trim());
    var ok = m != null && (m[1]!.isNotEmpty || m[2]!.isNotEmpty);
    if (ok) {
      if (m[1]!.isEmpty) {
        start = max(0, len - int.parse(m[2]!)); // suffix: last n bytes
      } else {
        start = int.parse(m[1]!);
        if (m[2]!.isNotEmpty) end = min(int.parse(m[2]!), len - 1);
      }
      ok = start < len && start <= end;
    }
    if (!ok) {
      res
        ..statusCode = HttpStatus.requestedRangeNotSatisfiable
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */$len');
      return res.close();
    }
    res
      ..statusCode = HttpStatus.partialContent
      ..headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$len');
  }
  res.contentLength = len == 0 ? 0 : end - start + 1;
  if (req.method == 'HEAD' || len == 0) return res.close();
  await res.addStream(f.openRead(start, end + 1));
  await res.close();
}
