// Atomic, durable writes: temporary file in the same folder, fsync, rename
// to the final name, fsync of the folder. After a power loss either the old
// file or the new one remains, never a half-written one.
//
// dart:io cannot fsync a folder (File.open rejects folders and Directory
// has no sync): on Linux and macOS libc open+fsync is used through FFI. On
// Windows folders are not synced and MoveFileEx is enough.
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'windows_retry.dart';

typedef _OpenC = Int32 Function(Pointer<Utf8>, Int32, VarArgs<(Int32,)>);
typedef _OpenD = int Function(Pointer<Utf8>, int, int);
typedef _FdC = Int32 Function(Int32);
typedef _FdD = int Function(int);

final DynamicLibrary _libc = DynamicLibrary.process();
final _OpenD _open = _libc.lookupFunction<_OpenC, _OpenD>('open');
final _FdD _fsync = _libc.lookupFunction<_FdC, _FdD>('fsync');
final _FdD _close = _libc.lookupFunction<_FdC, _FdD>('close');

/// Suffix of temporary files: excluded from synchronisation.
const String partSuffix = '.minesyncpart';

final _rng = Random.secure();

/// Temporary name next to [path].
String tempPathFor(String path) => '$path.${_rng.nextInt(1 << 32).toRadixString(36)}$partSuffix';

/// Synchronous fsync of a folder. No-op on Windows.
void fsyncDirSync(String dir) {
  if (Platform.isWindows) return;
  final p = dir.toNativeUtf8();
  try {
    // O_RDONLY = 0 everywhere; O_DIRECTORY changes value between architectures.
    final fd = _open(p, 0, 0);
    if (fd < 0) throw FileSystemException('opening the folder failed', dir);
    final r = _fsync(fd);
    _close(fd);
    if (r != 0) throw FileSystemException('folder fsync failed', dir);
  } finally {
    malloc.free(p);
  }
}

/// fsync of a folder off the event loop (the FFI call blocks).
Future<void> fsyncDir(String dir) async {
  if (Platform.isWindows) return;
  await Isolate.run(() => fsyncDirSync(dir));
}

/// Writes [bytes] to [path] atomically and durably.
Future<void> writeAtomic(String path, List<int> bytes) async {
  final tmp = tempPathFor(path);
  final raf = await File(tmp).open(mode: FileMode.writeOnly);
  try {
    await raf.writeFrom(bytes);
    await raf.flush(); // fsync(2) on the VM's I/O thread pool
  } catch (_) {
    await raf.close();
    await _deleteQuietly(tmp);
    rethrow;
  }
  await raf.close();
  await commitTemp(tmp, path);
}

/// Synchronous version of [writeAtomic].
void writeAtomicSync(String path, List<int> bytes) {
  final tmp = tempPathFor(path);
  final raf = File(tmp).openSync(mode: FileMode.writeOnly);
  try {
    raf
      ..writeFromSync(bytes)
      ..flushSync();
  } catch (_) {
    raf.closeSync();
    _deleteQuietlySync(tmp);
    rethrow;
  }
  raf.closeSync();
  try {
    renameRetryingSync(File(tmp), path);
  } catch (_) {
    _deleteQuietlySync(tmp);
    rethrow;
  }
  fsyncDirSync(File(path).parent.path);
}

/// Brings an already synced temporary file to the final name and makes the
/// rename durable.
Future<void> commitTemp(String tmp, String path) async {
  try {
    await renameRetrying(File(tmp), path);
  } catch (_) {
    await _deleteQuietly(tmp);
    rethrow;
  }
  await fsyncDir(File(path).parent.path);
}

/// Writes [bytes] to a synced temporary file and returns its path (for
/// whoever must check the content before [commitTemp]).
Future<String> writeTemp(String path, Uint8List bytes) async {
  final tmp = tempPathFor(path);
  final raf = await File(tmp).open(mode: FileMode.writeOnly);
  try {
    await raf.writeFrom(bytes);
    await raf.flush();
  } finally {
    await raf.close();
  }
  return tmp;
}

Future<void> _deleteQuietly(String p) async {
  try {
    await File(p).delete();
  } on FileSystemException {
    // already gone
  }
}

void _deleteQuietlySync(String p) {
  try {
    File(p).deleteSync();
  } on FileSystemException {
    // already gone
  }
}
