// Disk space and file permissions.
//
// Free space is read through an injectable [DiskProbe]: the disk_full tests
// use a fake value, [systemDiskProbe] is the real one from ms_core.
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:ms_core/ms_core.dart' show diskSpace;

/// Space of a volume, in bytes.
typedef DiskUsage = ({int free, int total});

/// Reads the space of the volume containing [path]; null if unknown.
typedef DiskProbe = DiskUsage? Function(String path);

const int _gib = 1 << 30;

/// Default minimum threshold: max(1 GiB, 2 % of the volume).
int defaultMinFree(int total) => math.max(_gib, total ~/ 50);

typedef _ChmodC = Int32 Function(Pointer<Utf8>, Uint32);
typedef _ChmodD = int Function(Pointer<Utf8>, int);

final DynamicLibrary _libc = DynamicLibrary.process();
final _ChmodD? _chmod = Platform.isWindows ? null : _libc.lookupFunction<_ChmodC, _ChmodD>('chmod');

/// Space of the volume containing [path]; null if the system does not answer.
DiskUsage? systemDiskProbe(String path) {
  try {
    final d = diskSpace(path);
    return (free: d.free, total: d.total);
  } on FileSystemException {
    return null;
  }
}

/// Whether [e] is a write that failed because the volume is full: ENOSPC
/// (28 on Linux and macOS) or EDQUOT (122 on Linux, 69 on macOS), and
/// ERROR_HANDLE_DISK_FULL (39) or ERROR_DISK_FULL (112) on Windows.
bool isNoSpace(Object e) {
  if (e is! FileSystemException) return false;
  final code = e.osError?.errorCode;
  if (code == null) return false;
  if (Platform.isWindows) return code == 39 || code == 112;
  if (Platform.isMacOS) return code == 28 || code == 69;
  return code == 28 || code == 122;
}

/// chmod(2) of the file [path]; no-op on Windows.
void chmodSync(String path, int mode) {
  final fn = _chmod;
  if (fn == null) return;
  final p = path.toNativeUtf8();
  try {
    if (fn(p, mode) != 0) throw FileSystemException('chmod failed', path);
  } finally {
    malloc.free(p);
  }
}

final _sizeRe = RegExp(r'^\s*([0-9]+(?:\.[0-9]+)?)\s*([a-zA-Z]*)\s*$');

/// Parses a size such as `5GiB`, `500MB`, `1024`, `1.5 GiB`.
/// Throws [FormatException] if the number is missing or the unit is unknown.
int parseBytes(String v) {
  final m = _sizeRe.firstMatch(v);
  if (m == null) throw FormatException('invalid size: "$v"');
  final n = double.parse(m[1]!);
  final mult = switch (m[2]!.toLowerCase()) {
    '' || 'b' => 1,
    'k' || 'kb' => 1000,
    'kib' => 1 << 10,
    'm' || 'mb' => 1000 * 1000,
    'mib' => 1 << 20,
    'g' || 'gb' => 1000 * 1000 * 1000,
    'gib' => 1 << 30,
    't' || 'tb' => 1000 * 1000 * 1000 * 1000,
    'tib' => 1 << 40,
    _ => throw FormatException('unità sconosciuta: "$v"'),
  };
  return (n * mult).round();
}
