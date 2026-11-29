// Compressione dei blob in transito (Content-Encoding: gzip). I blob sono al
// più di un chunk (2 MiB): si comprimono interi in un altro isolate, così il
// lavoro non ferma l'interfaccia, e si mandano compressi solo se conviene.
// Sui region file di Minecraft, che contengono chunk già compressi con zlib,
// il livello 1 toglie circa il 17% a circa 70 MB/s per core; livelli più alti
// non danno di più.
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

/// Blob più grandi di così passano senza compressione (non dovrebbero
/// esistercene: i file grandi sono divisi in chunk).
const int gzipMaxBlob = 4 << 20;

/// Sotto questa dimensione il guadagno non vale la richiesta in più di CPU.
const int gzipMinBlob = 1024;

/// Si manda compresso solo se pesa al più questa frazione dell'originale.
const double gzipWorthRatio = 0.95;

/// Vero se l'inizio di [b] dice che il contenuto è già compresso (zip e
/// jar, gzip, png, jpeg, zstd, xz, 7z, ogg): comprimerlo costerebbe CPU per
/// niente.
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

/// [raw] compresso in gzip, o null se non conviene (troppo piccolo o grande,
/// già compresso, guadagno sotto il 5%).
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
