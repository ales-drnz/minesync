// File permissions on Linux and macOS: dart:io reads the mode
// (FileStat.mode) but cannot change it, so libc chmod through FFI.
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _ChmodLinuxC = Int32 Function(Pointer<Utf8>, Uint32);
typedef _ChmodMacC = Int32 Function(Pointer<Utf8>, Uint16);
typedef _ChmodD = int Function(Pointer<Utf8>, int);

final _ChmodD? _chmod = Platform.isWindows
    ? null
    : Platform.isMacOS
    ? DynamicLibrary.process().lookupFunction<_ChmodMacC, _ChmodD>('chmod')
    : DynamicLibrary.process().lookupFunction<_ChmodLinuxC, _ChmodD>('chmod');

/// 0 if the mode was set (or on Windows, where there is nothing to do).
int _setMode(String path, int mode) {
  final f = _chmod;
  if (f == null) return 0;
  final p = path.toNativeUtf8();
  try {
    return f(p, mode);
  } finally {
    malloc.free(p);
  }
}

/// chmod(2) of the file [path]; no-op on Windows.
void chmodSync(String path, int mode) {
  if (_setMode(path, mode) != 0) throw FileSystemException('chmod failed', path);
}

/// Sets the execute bit of [path] where the read one is set (like a
/// considerate `chmod +x`), or clears it. It does nothing on Windows.
/// Returns false if the file system refuses (e.g. EPERM on a USB stick).
bool setExecutable(String path, bool x) {
  if (_chmod == null) return true;
  final mode = FileStat.statSync(path).mode & 0x1ff; // 0o777
  final read = mode & 0x124; // 0o444
  final next = x ? mode | (read >> 2) : mode & ~0x49; // 0o111
  return next == mode || _setMode(path, next) == 0;
}
