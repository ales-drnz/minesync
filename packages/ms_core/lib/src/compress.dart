// Compression of blobs in transit (Content-Encoding: zstd, or gzip with
// hubs before 0.1.8). Blobs are at most one chunk (2 MiB): they are
// compressed whole, in another isolate when large, so the work does not
// stop the interface, and sent compressed only when it pays off.
//
// Measured on real worlds (docs/compression-2026-12.md): Minecraft region
// files already hold zlib-compressed chunks, so every codec lands within a
// point of the others (zstd-1 79.7 %, gzip-1 80.2 %), but zstd-1 in pure
// Dart compresses about 5x and decompresses about 3x faster than gzip-1.
// Hubs from 0.1.8 store a zstd blob as it arrives and serve it as it is.
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZstdDecoder, ZstdEncoder;

/// Blobs larger than this pass without compression (there should be none:
/// large files are split into chunks).
const int gzipMaxBlob = 4 << 20;

/// Below this size the gain is not worth the extra CPU request.
const int gzipMinBlob = 1024;

/// Sent compressed only if it weighs at most this fraction of the original.
const double gzipWorthRatio = 0.95;

/// True if the start of [b] says the content is already compressed (zip and
/// jar, gzip, png, jpeg, zstd, xz, 7z, ogg): compressing it would cost CPU
/// for nothing.
bool looksCompressed(Uint8List b) {
  if (b.length < 4) return false;
  bool starts(List<int> m) {
    for (var i = 0; i < m.length; i++) {
      if (b[i] != m[i]) return false;
    }
    return true;
  }

  return starts(const [0x50, 0x4b, 0x03, 0x04]) || // zip, jar
      starts(const [0x1f, 0x8b]) || // gzip
      starts(const [0x89, 0x50, 0x4e, 0x47]) || // png
      starts(const [0xff, 0xd8, 0xff]) || // jpeg
      starts(const [0x28, 0xb5, 0x2f, 0xfd]) || // zstd
      starts(const [0xfd, 0x37, 0x7a, 0x58]) || // xz
      starts(const [0x37, 0x7a, 0xbc, 0xaf]) || // 7z
      starts(const [0x4f, 0x67, 0x67, 0x53]); // ogg
}

/// [raw] compressed with gzip, or null if it does not pay off (too small or
/// large, already compressed, gain below 5%).
Future<Uint8List?> gzipIfWorth(Uint8List raw) async {
  if (raw.length < gzipMinBlob || raw.length > gzipMaxBlob || looksCompressed(raw)) {
    return null;
  }
  final z = raw.length < (64 << 10)
      ? _gzip(raw)
      : await Isolate.run(() => _gzip(raw), debugName: 'gzip');
  return z.length <= raw.length * gzipWorthRatio ? z : null;
}

Uint8List _gzip(Uint8List raw) => Uint8List.fromList(ZLibCodec(level: 1, gzip: true).encode(raw));

/// How a blob travels: the `Content-Encoding` value.
enum BlobCoding {
  zstd('zstd'),
  gzip('gzip');

  const BlobCoding(this.header);

  /// Value of the `Content-Encoding` header.
  final String header;
}

/// The zstd level for blobs: level 1 is about twice as fast as 3 for
/// 0.4 points more size.
const int zstdBlobLevel = 1;

/// [raw] compressed with [coding], or null if it does not pay off (too
/// small or large, already compressed, gain below 5%).
Future<Uint8List?> compressIfWorth(Uint8List raw, BlobCoding coding) async {
  if (coding == BlobCoding.gzip) return gzipIfWorth(raw);
  if (raw.length < gzipMinBlob || raw.length > gzipMaxBlob || looksCompressed(raw)) {
    return null;
  }
  final z = raw.length < (64 << 10)
      ? zstdEncode(raw)
      : await Isolate.run(() => zstdEncode(raw), debugName: 'zstd');
  return z.length <= raw.length * gzipWorthRatio ? z : null;
}

/// One zstd frame of [raw] at [zstdBlobLevel], with its content size in
/// the header (see [zstdContentSize]).
Uint8List zstdEncode(Uint8List raw) => ZstdEncoder(level: zstdBlobLevel).encodeBytes(raw);

/// Decodes the zstd frame [z], which must hold exactly [size] bytes.
/// Throws [FormatException] if it cannot be decoded, holds more or fewer
/// bytes, or would expand beyond [size] (a small body that decompresses to
/// gigabytes stops at [size]). The frame has no checksum: a damaged frame
/// can decode to wrong bytes, which the caller's SHA-256 check catches.
Uint8List zstdDecode(Uint8List z, int size) {
  final Uint8List out;
  try {
    out = ZstdDecoder().decodeBytes(z, verify: true, maxOutputSize: size);
  } on FormatException {
    rethrow;
  } on Object catch (e) {
    throw FormatException('zstd: $e');
  }
  if (out.length != size) {
    throw FormatException('zstd: ${out.length} bytes, expected $size');
  }
  return out;
}

/// Like [zstdDecode], in another isolate when the blob is large.
Future<Uint8List> zstdDecodeAsync(Uint8List z, int size) => size < (256 << 10)
    ? Future.sync(() => zstdDecode(z, size))
    : Isolate.run(() => zstdDecode(z, size), debugName: 'unzstd');

/// The content size written in the header of the zstd frame starting at
/// [b], or null if [b] is not a zstd frame or does not say.
int? zstdContentSize(Uint8List b) {
  if (b.length < 6 || b[0] != 0x28 || b[1] != 0xb5 || b[2] != 0x2f || b[3] != 0xfd) return null;
  final fhd = b[4];
  final fcsFlag = fhd >> 6;
  final single = (fhd >> 5) & 1 == 1;
  final dictFlag = fhd & 3;
  final pos = 5 + (single ? 0 : 1) + const [0, 1, 2, 4][dictFlag];
  final n = fcsFlag == 0 ? (single ? 1 : 0) : 1 << fcsFlag;
  if (n == 0 || b.length < pos + n) return null;
  var v = 0;
  for (var i = n - 1; i >= 0; i--) {
    v = v * 256 + b[pos + i];
  }
  return n == 2 ? v + 256 : v;
}
