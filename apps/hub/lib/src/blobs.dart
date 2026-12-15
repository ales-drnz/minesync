// Global blob store, addressed by SHA-256: blobs/<h[0:2]>/<h>, or
// blobs/<h[0:2]>/<h>.zst for a blob a client uploaded as zstd (from 0.1.8).
// The .zst file is the client's frame as it arrived, checked by decoding it:
// it is served as it is to clients that accept zstd, and decoded for
// everything else (old clients, ranges, ZIP export, packs, world map).
// The hash is always that of the decoded bytes; blobs stored before 0.1.8
// stay raw. Readers go through [BlobStore.openRaw], [BlobStore.readRange] or
// [BlobStore.readRaw], never the file paths.
//
// An upload streams into tmp/ computing the hash while writing, rejects
// bytes beyond the declared size and moves to the final name only if hash
// and size match. The body is never entirely in memory: `await for` keeps
// the socket paused until the current chunk is written, so at most one
// chunk (<= ~6 MiB, measured) is in memory per active upload, and active
// uploads are at most [maxUploads].
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';

import 'mutex.dart';

final class BlobStore {
  BlobStore(this.root, {int maxUploads = 4}) : uploads = Semaphore(maxUploads);

  final String root;

  /// Uploads reading the body in parallel; the others wait in a queue
  /// without reading from the socket.
  final Semaphore uploads;

  final _rng = Random.secure();

  String get blobsDir => '$root/blobs';
  String get tmpDir => '$root/tmp';

  /// Path of blob [h] stored raw (already validated with [isHash]).
  String pathOf(String h) => '$blobsDir/${h.substring(0, 2)}/$h';

  /// Path of blob [h] stored as a zstd frame.
  String zstPathOf(String h) => '${pathOf(h)}.zst';

  /// Recently decoded zstd blobs: the world map reads a region file in many
  /// small pieces, and a blob (at most 2 MiB) is decoded whole.
  final _decoded = <String, Uint8List>{}; // insertion order: oldest first
  static const _decodedKeep = 4;

  /// Creates the folders and empties tmp/ (uploads interrupted by a crash).
  Future<int> open() async {
    await Directory(blobsDir).create(recursive: true);
    final tmp = Directory(tmpDir);
    var n = 0;
    if (await tmp.exists()) {
      await for (final e in tmp.list()) {
        await e.delete(recursive: true);
        n++;
      }
    } else {
      await tmp.create(recursive: true);
    }
    return n;
  }

  bool has(String h) => File(pathOf(h)).existsSync() || File(zstPathOf(h)).existsSync();

  /// Whether [h] is stored as zstd only (a raw copy wins when both exist).
  bool isZstd(String h) => !File(pathOf(h)).existsSync() && File(zstPathOf(h)).existsSync();

  /// Size of blob [h] once decoded, or null if it is not stored. For a
  /// zstd blob it is the size in the frame header, checked at upload.
  int? rawSize(String h) {
    try {
      return File(pathOf(h)).lengthSync();
    } on FileSystemException {
      // not raw
    }
    try {
      final raf = File(zstPathOf(h)).openSync();
      try {
        return zstdContentSize(raf.readSync(18));
      } finally {
        raf.closeSync();
      }
    } on FileSystemException {
      return null;
    }
  }

  /// Bytes blob [h] takes on disk (0 if it is not there).
  int storedLength(String h) {
    var n = 0;
    for (final p in [pathOf(h), zstPathOf(h)]) {
      try {
        n += File(p).lengthSync();
      } on FileSystemException {
        // not in this form
      }
    }
    return n;
  }

  /// Whether the blob [h] is stored with exactly [size] bytes. A push that
  /// declares another size for a blob already present is either wrong
  /// (its generation would carry a size the blob does not have) or right
  /// about a stored copy that got truncated: either way the blob counts as
  /// missing, and the upload, which checks hash and size, settles it.
  bool hasSized(String h, int size) => rawSize(h) == size;

  /// The whole decoded content of blob [h]. Throws [FileSystemException]
  /// if it is not stored, or if a zstd copy no longer decodes to [h].
  Future<Uint8List> readRaw(String h) async {
    final raw = File(pathOf(h));
    if (raw.existsSync()) {
      try {
        return await raw.readAsBytes();
      } on FileSystemException {
        if (raw.existsSync()) rethrow; // deleted in the meantime: try .zst
      }
    }
    final hit = _decoded.remove(h);
    if (hit != null) return _decoded[h] = hit;
    final z = await File(zstPathOf(h)).readAsBytes();
    final size = zstdContentSize(z);
    final Uint8List out;
    try {
      if (size == null || size > blobMax) throw const FormatException('no content size');
      out = await zstdDecodeAsync(z, size);
    } on FormatException catch (e) {
      throw FileSystemException('blob $h: stored zstd frame unreadable ($e)', zstPathOf(h));
    }
    _decoded[h] = out;
    while (_decoded.length > _decodedKeep) {
      _decoded.remove(_decoded.keys.first);
    }
    return out;
  }

  /// Bytes [from] to [to] (exclusive) of blob [h], decoded.
  Future<Uint8List> readRange(String h, int from, int to) async {
    final raw = File(pathOf(h));
    if (raw.existsSync()) {
      final raf = await raw.open();
      try {
        await raf.setPosition(from);
        final out = Uint8List(to - from);
        final got = await raf.readInto(out);
        if (got != out.length) throw FileSystemException('blob shorter than expected', h);
        return out;
      } finally {
        await raf.close();
      }
    }
    final all = await readRaw(h);
    if (to > all.length) throw FileSystemException('blob shorter than expected', h);
    return Uint8List.sublistView(all, from, to);
  }

  /// The decoded content of blob [h] as a stream: read in 64 KiB blocks
  /// when raw, decoded whole (at most 2 MiB) when zstd.
  Stream<List<int>> openRaw(String h) {
    final raw = File(pathOf(h));
    if (raw.existsSync()) return raw.openRead();
    return Stream.fromFuture(readRaw(h));
  }

  /// Largest decoded blob accepted: one chunk ([chunkMax]).
  static const blobMax = chunkMax;

  /// Receives blob [h] of [size] decoded bytes as a zstd frame from [body]
  /// and stores the frame as it is, once it decodes to exactly [size]
  /// bytes hashing to [h]. The frame is at most a few bytes longer than its
  /// content: a body beyond [size] + 1 KiB is `too_large`. The same errors
  /// and guarantees as [put].
  Future<void> putZstd(String h, int size, Stream<List<int>> body) async {
    final buf = BytesBuilder(copy: false);
    await for (final chunk in body) {
      buf.add(chunk);
      if (buf.length > size + 1024) {
        throw ApiError(
          ErrorCode.tooLarge,
          'blob $h: zstd body larger than the declared $size',
          details: {'size': size},
        );
      }
    }
    final z = buf.takeBytes();
    final Uint8List raw;
    try {
      if (zstdContentSize(z) != size) {
        throw FormatException('content size ${zstdContentSize(z)}, expected $size');
      }
      raw = await zstdDecodeAsync(z, size);
    } on FormatException catch (e) {
      throw ApiError(ErrorCode.badHash, 'blob $h: bad zstd body ($e)', details: {'size': size});
    }
    final got = sha256Hex(raw);
    if (got != h) {
      throw ApiError(ErrorCode.badHash, 'blob $h: content hashes to $got', details: {'got': got});
    }
    final tmp = '$tmpDir/$h.${_rng.nextInt(1 << 32).toRadixString(36)}.up';
    var ok = false;
    try {
      final raf = await File(tmp).open(mode: FileMode.writeOnly);
      try {
        await raf.writeFrom(z);
        await raf.flush(); // fsync(2) of the file
      } finally {
        await raf.close();
      }
      final dir = Directory('$blobsDir/${h.substring(0, 2)}');
      if (!dir.existsSync()) {
        await dir.create();
        await fsyncDir(blobsDir); // the new folder is durable
      }
      await commitTemp(tmp, zstPathOf(h));
      ok = true;
    } finally {
      if (!ok) {
        try {
          await File(tmp).delete();
        } on FileSystemException {
          // already gone
        }
      }
    }
  }

  /// Receives blob [h] of [size] bytes from [body]. Throws [ApiError]
  /// `too_large` at the first byte beyond [size], `bad_hash` if size or
  /// hash do not match; stream errors (client dropped) pass through. In
  /// every error case nothing is left on disk.
  Future<void> put(String h, int size, Stream<List<int>> body) async {
    final tmp = '$tmpDir/$h.${_rng.nextInt(1 << 32).toRadixString(36)}.up';
    final raf = await File(tmp).open(mode: FileMode.writeOnly);
    final ctx = backend.newCtx();
    var n = 0;
    var closed = false, ok = false;
    try {
      await for (final chunk in body) {
        n += chunk.length;
        if (n > size) {
          throw ApiError(
            ErrorCode.tooLarge,
            'blob $h: more bytes than the declared $size',
            details: {'size': size},
          );
        }
        final data = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
        ctx.update(data);
        await raf.writeFrom(data);
      }
      if (n != size) {
        throw ApiError(
          ErrorCode.badHash,
          'blob $h: got $n bytes, expected $size',
          details: {'size': size, 'got': n},
        );
      }
      final got = hex(ctx.finish());
      if (got != h) {
        throw ApiError(ErrorCode.badHash, 'blob $h: content hashes to $got', details: {'got': got});
      }
      await raf.flush(); // fsync(2) of the file
      await raf.close();
      closed = true;
      final dir = Directory('$blobsDir/${h.substring(0, 2)}');
      if (!dir.existsSync()) {
        await dir.create();
        await fsyncDir(blobsDir); // the new folder is durable
      }
      await commitTemp(tmp, pathOf(h));
      ok = true;
    } finally {
      ctx.dispose();
      if (!closed) {
        try {
          await raf.close();
        } catch (_) {
          // already closed
        }
      }
      if (!ok) {
        try {
          await File(tmp).delete();
        } on FileSystemException {
          // already gone
        }
      }
    }
  }

  /// All the blobs present.
  Future<Set<String>> list() async {
    final out = <String>{};
    await for (final d in Directory(blobsDir).list()) {
      if (d is! Directory) continue;
      await for (final f in d.list()) {
        var name = f.uri.pathSegments.last;
        if (name.endsWith('.zst')) name = name.substring(0, name.length - 4);
        if (f is File && isHash(name)) out.add(name);
      }
    }
    return out;
  }

  /// Deletes blob [h] in every form, synchronously (see the GC). True if
  /// it was there.
  bool deleteSync(String h) {
    _decoded.remove(h);
    var any = false;
    for (final p in [pathOf(h), zstPathOf(h)]) {
      try {
        File(p).deleteSync();
        any = true;
      } on FileSystemException {
        // not in this form
      }
    }
    return any;
  }
}
