// Compression of blobs in transit (Content-Encoding: gzip). Blobs are at
// most one chunk (2 MiB): they are compressed whole in another isolate, so
// the work does not stop the interface, and sent compressed only when it
// pays off. On Minecraft region files, which contain chunks already
// compressed with zlib, level 1 saves about 17% at about 70 MB/s per core;
// higher levels give no more.
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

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
