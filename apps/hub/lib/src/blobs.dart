// Global blob store, addressed by SHA-256: blobs/<h[0:2]>/<h>.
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

  /// Path of blob [h] (already validated with [isHash]).
  String pathOf(String h) => '$blobsDir/${h.substring(0, 2)}/$h';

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

  bool has(String h) => File(pathOf(h)).existsSync();

  /// Whether the blob [h] is stored with exactly [size] bytes. A push that
  /// declares another size for a blob already present is either wrong
  /// (its generation would carry a size the blob does not have) or right
  /// about a stored copy that got truncated: either way the blob counts as
  /// missing, and the upload, which checks hash and size, settles it.
  bool hasSized(String h, int size) {
    try {
      return File(pathOf(h)).lengthSync() == size;
    } on FileSystemException {
      return false;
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
        final name = f.uri.pathSegments.last;
        if (f is File && isHash(name)) out.add(name);
      }
    }
    return out;
  }

  /// Deletes blob [h], synchronously (see the GC). True if it was there.
  bool deleteSync(String h) {
    try {
      File(pathOf(h)).deleteSync();
      return true;
    } on FileSystemException {
      return false;
    }
  }
}
