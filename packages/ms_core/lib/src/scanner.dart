// Scan of a local folder: produces the manifest of what is on disk, reusing
// hashes already computed when size and modification time prove the file
// has not changed.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:ms_protocol/ms_protocol.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

import 'atomic.dart';
import 'hasher.dart';

/// A file modified less than this ago can still change within the same mtime
/// tick: its cache entry is not reused at the next scan.
const Duration racyWindow = Duration(seconds: 2);

/// A write temporary older than this is a leftover to delete (a more recent
/// one may belong to a write still in progress).
const Duration orphanPartAge = Duration(minutes: 1);

/// Reads of a file that changes while being read, before leaving it out.
const int stableTries = 4;

/// Hash cache entry.
final class CacheEntry {
  const CacheEntry({
    required this.size,
    required this.mtime,
    required this.h,
    required this.chunks,
    required this.x,
    this.racy = false,
    this.hdr,
    this.hdrAt,
  });

  factory CacheEntry.fromJson(Object? j) {
    final l = j as List<Object?>;
    final c = l[3] as List<Object?>?;
    return CacheEntry(
      size: l[0] as int,
      mtime: l[1] as int,
      h: l[2] as String,
      chunks: c == null ? null : [for (final k in c) Chunk.fromJson(k)],
      x: l[4] == true,
      racy: l.length > 5 && l[5] == true,
      hdr: l.length > 6 ? l[6] as String? : null,
      hdrAt: l.length > 7 ? l[7] as int? : null,
    );
  }

  final int size;

  /// Modification time in microseconds since the epoch.
  final int mtime;
  final String h;
  final List<Chunk>? chunks;
  final bool x;

  /// Modified right around the scan: to be rechecked next time.
  final bool racy;

  /// Region file with an unreliable date: hash of the header (chunk
  /// positions and timestamps, 8 KiB) and the second at which it was read.
  final String? hdr;
  final int? hdrAt;

  FileEntry get entry => FileEntry(size: size, h: h, chunks: chunks, x: x);

  List<Object?> toJson() => [
    size,
    mtime,
    h,
    chunks == null ? null : [for (final c in chunks!) c.toJson()],
    x,
    if (racy || hdr != null) racy,
    if (hdr != null) ...[hdr, hdrAt],
  ];
}

/// Hash cache of a folder, by relative path.
final class HashCache {
  HashCache([Map<String, CacheEntry>? entries]) : entries = entries ?? {};

  /// Reads the cache; a missing or unreadable file gives an empty cache (it
  /// only costs rehashing everything, never wrong data).
  static HashCache load(String path) {
    try {
      final j = jsonDecode(File(path).readAsStringSync());
      final m = (j as Map<String, Object?>)['files'] as Map<String, Object?>;
      return HashCache({for (final e in m.entries) e.key: CacheEntry.fromJson(e.value)});
    } on Object {
      return HashCache();
    }
  }

  final Map<String, CacheEntry> entries;

  Future<void> save(String path) => writeAtomic(
    path,
    utf8.encode(
      jsonEncode({
        'v': 1,
        'files': {for (final e in entries.entries) e.key: e.value.toJson()},
      }),
    ),
  );
}

/// The scan cannot continue (not a problem with a single file).
final class ScanException implements Exception {
  const ScanException(this.kind, this.path);

  /// `dirSymlink`: a folder is a symbolic link; its content would vanish
  /// from the manifest and the push would delete it for everyone.
  final String kind;
  final String path;

  @override
  String toString() => 'ScanException($kind): $path';
}

/// Result of a scan.
final class ScanResult {
  ScanResult(
    this.manifest,
    this.cache,
    this.unreadable,
    this.badNames,
    this.caseDups, {
    this.parts = const [],
  });

  final Manifest manifest;
  final HashCache cache;

  /// Files (or folders, with a trailing "/") that could not be read:
  /// locked, without permissions, or that kept changing.
  final List<String> unreadable;

  /// Non-portable names (valid on this system but not on all): skipped.
  final List<String> badNames;

  /// Paths removed because they equal another one except for case.
  final List<String> caseDups;

  /// Write temporaries (`*.minesyncpart`) found in the folder, older than
  /// [orphanPartAge]: leftovers of a pull or a write interrupted by a kill
  /// or a power off. Operating system paths.
  final List<String> parts;

  /// Paths skipped for any reason: whoever pushes must keep their hub
  /// version instead of deleting them.
  Iterable<String> get skipped => [...unreadable, ...badNames, ...caseDups];
}

/// True if the file is a Minecraft region file.
bool isRegionFile(String rel) {
  final l = rel.toLowerCase();
  return l.endsWith('.mca') || l.endsWith('.mcr');
}

/// True if size and date are not enough to say the file is unchanged.
/// On Windows this holds for region files: while the server keeps them open
/// the modification time does not update, and a comparison by date would
/// silently skip the very regions just saved.
bool mtimeUnreliable(String rel) => Platform.isWindows && isRegionFile(rel);

/// Bytes of a region file header: 4 KiB of chunk positions and 4 KiB of
/// timestamps (seconds) of the last write of each.
const int regionHeaderBytes = 8192;

/// Hash of the header of the region file [osPath] and the most recent
/// timestamp of its chunks; null if the file is shorter or unreadable.
Future<(String, int)?> readRegionHeader(String osPath) async {
  RandomAccessFile? f;
  try {
    f = await File(osPath).open();
    final b = await f.read(regionHeaderBytes);
    if (b.length < regionHeaderBytes) return null;
    var newest = 0;
    for (var i = 4096; i < regionHeaderBytes; i += 4) {
      final t = b[i] << 24 | b[i + 1] << 16 | b[i + 2] << 8 | b[i + 3];
      if (t > newest) newest = t;
    }
    return (sha256Hex(b), newest);
  } on FileSystemException {
    return null;
  } finally {
    await f?.close();
  }
}

/// Scans [root] excluding [exclusions]. [prior] is the cache of the previous
/// scan. [onFile] is called for every included file.
Future<ScanResult> scanTree(
  String root,
  Exclusions exclusions, {
  HashCache? prior,
  HashPool? pool,
  DateTime? now,
  void Function(String rel, bool hashed)? onFile,
  bool trustRegionHeaders = false,
  bool Function(String rel) unreliable = mtimeUnreliable,
}) async {
  final hp = pool ?? HashPool.shared;
  final old = prior?.entries ?? const {};
  final clock = now ?? DateTime.now();
  final files = <String, FileEntry>{};
  final cache = <String, CacheEntry>{};
  final unreadable = <String>[];
  final badNames = <String>[];
  final pending = <Future<void>>[];

  final clockSec = clock.millisecondsSinceEpoch ~/ 1000;

  Future<void> hashOne(String rel, String osPath, int size0, DateTime modified0) async {
    var size = size0, modified = modified0;
    // header read before the content: a write during the hash has a
    // timestamp no older than clockSec and makes it non-reusable
    final hdr = unreliable(rel) ? await readRegionHeader(osPath) : null;
    for (var attempt = 0; attempt < stableTries; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(Duration(milliseconds: 50 * attempt));
        final again = await FileStat.stat(osPath);
        if (again.type == FileSystemEntityType.notFound) return;
        size = again.size;
        modified = again.modified;
      }
      final FileHash r;
      try {
        r = await hp.file(osPath);
      } on FileSystemException {
        if (!await File(osPath).exists()) return; // deleted while reading
        // locked by another process, antivirus, permissions: skipped
        unreadable.add(rel);
        return;
      }
      final after = await FileStat.stat(osPath);
      if (after.size == size && after.modified == modified && r.size == after.size) {
        final x = _execBit(rel, after, old[rel]);
        final mtime = after.modified.microsecondsSinceEpoch;
        final racy = clock.difference(after.modified) < racyWindow;
        cache[rel] = CacheEntry(
          size: r.size,
          mtime: mtime,
          h: r.h,
          chunks: r.chunks,
          x: x,
          racy: racy,
          hdr: hdr?.$1,
          hdrAt: hdr == null ? null : clockSec,
        );
        files[rel] = FileEntry(size: r.size, h: r.h, chunks: r.chunks, x: x);
        onFile?.call(rel, true);
        return;
      }
    }
    unreadable.add(rel);
  }

  // the walk (listing, type and date of every file) runs in another isolate
  // with synchronous calls: on the UI isolate every await would wait for
  // the event loop, and on thousands of files the scan took minutes
  final walked = await _walkInIsolate(root, exclusions);
  unreadable.addAll(walked.unreadable);
  badNames.addAll(walked.badNames);
  for (final f in walked.files) {
    final ce = old[f.rel];
    final reusable =
        ce != null &&
        ce.size == f.size &&
        ce.mtime == f.mtime &&
        !ce.racy &&
        (f.size < chunkThreshold || ce.chunks != null) &&
        !unreliable(f.rel);
    if (reusable) {
      final x = _execBitMode(f.rel, f.mode, ce.size, ce.mtime, ce);
      final kept = CacheEntry(size: ce.size, mtime: ce.mtime, h: ce.h, chunks: ce.chunks, x: x);
      cache[f.rel] = kept;
      files[f.rel] = kept.entry;
      onFile?.call(f.rel, false);
    } else if (trustRegionHeaders &&
        ce != null &&
        ce.hdr != null &&
        ce.hdrAt != null &&
        !ce.racy &&
        ce.size == f.size &&
        (f.size < chunkThreshold || ce.chunks != null) &&
        unreliable(f.rel)) {
      // snapshot during the game with an unreliable date (Windows): the
      // region file is unchanged if its header is, which Minecraft rewrites
      // at every saved chunk, and no chunk is newer than the read of that
      // time. A scan with the server off rehashes anyway.
      pending.add(() async {
        final now = await readRegionHeader(f.os);
        if (now != null && now.$1 == ce.hdr && now.$2 < ce.hdrAt!) {
          final x = _execBitMode(f.rel, f.mode, ce.size, ce.mtime, ce);
          cache[f.rel] = CacheEntry(
            size: ce.size,
            mtime: f.mtime,
            h: ce.h,
            chunks: ce.chunks,
            x: x,
            hdr: ce.hdr,
            hdrAt: ce.hdrAt,
          );
          files[f.rel] = cache[f.rel]!.entry;
          onFile?.call(f.rel, false);
        } else {
          await hashOne(f.rel, f.os, f.size, DateTime.fromMicrosecondsSinceEpoch(f.mtime));
        }
      }());
    } else {
      pending.add(hashOne(f.rel, f.os, f.size, DateTime.fromMicrosecondsSinceEpoch(f.mtime)));
    }
  }
  await Future.wait(pending);

  // case collisions (also between folders, or between a file and a
  // folder): the first in order is kept
  final ordered = files.keys.toList()..sort(comparePaths);
  final caseDups = [for (final (_, rel) in caseCollisions(ordered)) rel];
  for (final rel in caseDups) {
    files.remove(rel);
    cache.remove(rel);
  }
  unreadable.sort(comparePaths);
  badNames.sort(comparePaths);
  final oldParts = clock.subtract(orphanPartAge).microsecondsSinceEpoch;
  return ScanResult(
    Manifest(files),
    HashCache(cache),
    unreadable,
    badNames,
    caseDups,
    parts: [
      for (final p in walked.parts)
        if (p.mtime < oldParts) p.os,
    ],
  );
}

String _baseName(String p) {
  final sep = Platform.pathSeparator;
  var s = p;
  while (s.endsWith(sep) && s.length > 1) {
    s = s.substring(0, s.length - 1);
  }
  return s.substring(s.lastIndexOf(sep) + 1);
}

/// Execute bit: on Linux and macOS from the file system; on Windows (NTFS
/// does not have it) the known one is kept if the file has not changed,
/// otherwise it is deduced from .sh scripts.
/// Like [_execBit], from the walk's values.
bool _execBitMode(String rel, int mode, int size, int mtime, CacheEntry? prior) {
  if (!Platform.isWindows) return mode & 0x49 != 0; // 0o111
  if (prior != null && prior.size == size && prior.mtime == mtime) return prior.x;
  return rel.toLowerCase().endsWith('.sh');
}

bool _execBit(String rel, FileStat st, CacheEntry? prior) {
  if (!Platform.isWindows) return st.mode & 0x49 != 0; // 0o111
  if (prior != null && prior.size == st.size && prior.mtime == st.modified.microsecondsSinceEpoch) {
    return prior.x;
  }
  return rel.toLowerCase().endsWith('.sh');
}

/// [_walkSync] in an isolate. A function of its own: the closure captures
/// only the two arguments (inside [scanTree] it would also drag along the
/// pool, which cannot be sent).
Future<_Walked> _walkInIsolate(String root, Exclusions exclusions) =>
    Isolate.run(() => _walkSync(root, exclusions));

/// A file found by the walk.
typedef _Found = ({String rel, String os, int size, int mtime, int mode});

/// Outcome of the synchronous walk.
typedef _Walked = ({
  List<_Found> files,
  List<String> unreadable,
  List<String> badNames,
  List<({String os, int mtime})> parts,
});

/// Walks [root] with synchronous calls (runs in a separate isolate): the
/// included files with size, date and permissions, the unreadable folders
/// and the non-portable names. [ScanException] for a folder that is a link.
_Walked _walkSync(String root, Exclusions exclusions) {
  final files = <_Found>[];
  final unreadable = <String>[];
  final badNames = <String>[];
  final parts = <({String os, int mtime})>[];

  void walk(String osDir, String relDir) {
    final List<FileSystemEntity> children;
    try {
      children = Directory(osDir).listSync(followLinks: false);
    } on FileSystemException {
      if (relDir.isEmpty) rethrow;
      unreadable.add('$relDir/');
      return;
    }
    for (final e in children) {
      final name = unorm.nfc(_baseName(e.path));
      if (name.isEmpty) continue;
      final rel = relDir.isEmpty ? name : '$relDir/$name';
      var type = FileSystemEntity.typeSync(e.path, followLinks: false);
      if (type == FileSystemEntityType.link) {
        final target = FileSystemEntity.typeSync(e.path);
        if (target == FileSystemEntityType.directory) {
          if (exclusions.excludesDir(rel)) continue;
          throw ScanException('dirSymlink', rel);
        }
        if (target != FileSystemEntityType.file) continue; // broken link
        type = FileSystemEntityType.file;
      }
      if (type == FileSystemEntityType.directory) {
        if (exclusions.excludesDir(rel)) continue;
        walk(e.path, rel);
        continue;
      }
      if (type != FileSystemEntityType.file) continue; // fifo, socket, device
      if (rel.endsWith(partSuffix)) {
        final st = FileStat.statSync(e.path);
        if (st.type == FileSystemEntityType.file) {
          parts.add((os: e.path, mtime: st.modified.microsecondsSinceEpoch));
        }
        continue;
      }
      if (exclusions.excludes(rel)) continue;
      if (checkPath(rel) != null) {
        badNames.add(rel);
        continue;
      }
      final st = FileStat.statSync(e.path); // follows links to files
      if (st.type == FileSystemEntityType.notFound) continue;
      files.add((
        rel: rel,
        os: e.path,
        size: st.size,
        mtime: st.modified.microsecondsSinceEpoch,
        mode: st.mode,
      ));
    }
  }

  walk(root, '');
  return (files: files, unreadable: unreadable, badNames: badNames, parts: parts);
}
