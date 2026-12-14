// Content-defined chunking (FastCDC with "normalized chunking") for large
// files, above all Minecraft region files: a save changes a few kB of a
// file of tens of MB, and with content-decided boundaries only the touched
// chunks change hash.
//
// The parameters and the gear table are part of the protocol: changing them
// makes equal files produce different chunks and defeats deduplication.
import 'dart:typed_data';

/// Never cut before 256 KiB.
const int chunkMin = 256 << 10;

/// Expected average cut: 512 KiB (2^19).
const int chunkAvg = 512 << 10;

/// Forced cut at 2 MiB.
const int chunkMax = 2 << 20;

const int _avgBits = 19;

// Masks with the bits at the top of the word: the gear hash shifts left,
// so only the high bits depend on the whole window (~64 bytes). Before the
// average the stricter mask is used (bits+2), after it the more permissive
// one (bits-2): sizes tighten around the average.
const int _maskS = ((1 << (_avgBits + 2)) - 1) << (64 - (_avgBits + 2));
const int _maskL = ((1 << (_avgBits - 2)) - 1) << (64 - (_avgBits - 2));

/// 256 deterministic pseudo-random values (splitmix64, fixed seed).
final Int64List gearTable = () {
  final t = Int64List(256);
  var x = 0x6d696e6573796e63; // "minesync" in ASCII: protocol 0.1 seed
  for (var i = 0; i < 256; i++) {
    x += 0x9e3779b97f4a7c15;
    var z = x;
    z = (z ^ (z >>> 30)) * 0xbf58476d1ce4e5b9;
    z = (z ^ (z >>> 27)) * 0x94d049bb133111eb;
    t[i] = z ^ (z >>> 31);
  }
  return t;
}();

/// State of the chunker on a stream. It is fed in blocks with [scan].
final class FastCdc {
  int _n = 0;
  int _gear = 0;

  /// Bytes in the current chunk.
  int get pending => _n;

  /// Scans [data] from [start] to [end] and returns the (exclusive) index of
  /// the first cut, or -1 if the current chunk does not close in this range.
  /// After a cut the state restarts from zero: call again from that index.
  int scan(Uint8List data, int start, int end) {
    final g = gearTable;
    var n = _n;
    var gear = _gear;
    var i = start;
    // The gear shifts left by one bit per byte: after 64 bytes a byte no
    // longer counts. Nothing is cut before chunkMin, so bytes are skipped up
    // to 64 before chunkMin without changing the result.
    const warm = chunkMin - 64;
    if (n < warm) {
      final skip = warm - n < end - i ? warm - n : end - i;
      i += skip;
      n += skip;
    }
    for (; i < end; i++) {
      gear = (gear << 1) + g[data[i]];
      n++;
      if (n < chunkMin) continue;
      final mask = n > chunkAvg ? _maskL : _maskS;
      if ((gear & mask) == 0 || n >= chunkMax) {
        _n = 0;
        _gear = 0;
        return i + 1;
      }
    }
    _n = n;
    _gear = gear;
    return -1;
  }

  void reset() {
    _n = 0;
    _gear = 0;
  }
}

/// Chunk boundaries of [data] (exclusive end indices); handy for tests and
/// for in-memory data.
List<int> chunkBoundaries(Uint8List data) {
  final c = FastCdc();
  final out = <int>[];
  var pos = 0;
  while (pos < data.length) {
    final cut = c.scan(data, pos, data.length);
    if (cut < 0) break;
    out.add(cut);
    pos = cut;
  }
  if (out.isEmpty || out.last != data.length) {
    if (data.isNotEmpty) out.add(data.length);
  }
  return out;
}
