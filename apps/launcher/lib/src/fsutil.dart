// Filesystem utilities for atomic and durable writes, and copies that
// preserve permissions and symlinks.
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

/// Writes [bytes] to [path] atomically: temporary file in the same folder,
/// fsync, rename over the original, fsync of the folder. Readers see either
/// the old content or the new one, never a half-written file.
Future<void> writeAtomic(String path, List<int> bytes) async {
  final tmp = '$path.tmp-$pid';
  final raf = await File(tmp).open(mode: FileMode.writeOnly);
  try {
    await raf.writeFrom(bytes);
    await raf.flush(); // fsync (FlushFileBuffers su Windows)
  } finally {
    await raf.close();
  }
  await renameRetry(tmp, path);
  fsyncDir(p.dirname(path));
}

/// Rename with a few retries: on Windows antivirus/indexer keep freshly
/// written files open for a few hundred ms (transient ERROR_ACCESS_DENIED /
/// SHARING_VIOLATION). Only those are retried: a missing source, a target
/// that exists or a full disk fail at once instead of after 20 s. On POSIX
/// the first attempt is enough.
Future<void> renameRetry(String from, String to, {bool dir = false}) async {
  for (var i = 0; ; i++) {
    try {
      if (dir) {
        await Directory(from).rename(to);
      } else {
        await File(from).rename(to);
      }
      return;
    } on FileSystemException catch (e) {
      if (!Platform.isWindows || i >= 20 || !isTransientWindowsError(e.osError?.errorCode)) {
        rethrow;
      }
      await Future<void>.delayed(Duration(milliseconds: 100 * (i + 1)));
    }
  }
}

/// Windows errors that another process holding the file causes and that go
/// away by themselves: ERROR_ACCESS_DENIED (5, also what Defender gives while
/// it scans), ERROR_SHARING_VIOLATION (32), ERROR_LOCK_VIOLATION (33). An
/// unknown code counts as transient, as before.
bool isTransientWindowsError(int? code) => code == null || code == 5 || code == 32 || code == 33;

/// Deletes recursively, without errors if it does not exist. Returns false if
/// it did not succeed (Windows: an exe in the folder is still running).
Future<bool> rmrf(String path) async {
  try {
    final t = await FileSystemEntity.type(path, followLinks: false);
    if (t == FileSystemEntityType.notFound) return true;
    if (t == FileSystemEntityType.directory) {
      await Directory(path).delete(recursive: true);
    } else {
      await File(path).delete();
    }
    return true;
  } on FileSystemException {
    return false;
  }
}

typedef _OpenC = Int32 Function(Pointer<Utf8>, Int32);
typedef _OpenD = int Function(Pointer<Utf8>, int);
typedef _FdC = Int32 Function(Int32);
typedef _FdD = int Function(int);

/// fsync of a folder (POSIX): makes a rename just done durable. dart:io does
/// not expose it, hence FFI on libc. Not needed on Windows (NTFS records
/// metadata in the journal) and it is a no-op.
void fsyncDir(String dir) {
  if (Platform.isWindows) return;
  final libc = DynamicLibrary.process();
  final open = libc.lookupFunction<_OpenC, _OpenD>('open');
  final fsync = libc.lookupFunction<_FdC, _FdD>('fsync');
  final close = libc.lookupFunction<_FdC, _FdD>('close');
  final cpath = dir.toNativeUtf8();
  try {
    final fd = open(cpath, 0 /* O_RDONLY */);
    if (fd < 0) return;
    fsync(fd);
    close(fd);
  } finally {
    malloc.free(cpath);
  }
}

typedef _ChmodC = Int32 Function(Pointer<Utf8>, Uint32);
typedef _ChmodD = int Function(Pointer<Utf8>, int);

/// chmod(2) via FFI (dart:io has no API for permissions). No-op on Windows.
void chmodPosix(String path, int mode) {
  if (Platform.isWindows) return;
  final f = DynamicLibrary.process().lookupFunction<_ChmodC, _ChmodD>('chmod');
  final c = path.toNativeUtf8();
  try {
    if (f(c, mode) != 0) throw FileSystemException('chmod failed', path);
  } finally {
    malloc.free(c);
  }
}

/// Recursive copy of [from] to [to] (which must not exist) preserving
/// relative symlinks and POSIX permissions. Used to install the starting
/// version included in the package (AppImage, MineSync.app).
Future<void> copyTree(String from, String to) async {
  await Directory(to).create(recursive: true);
  await for (final e in Directory(from).list(recursive: true, followLinks: false)) {
    final dest = p.join(to, p.relative(e.path, from: from));
    if (e is Link) {
      await Directory(p.dirname(dest)).create(recursive: true);
      await Link(dest).create(await e.target());
    } else if (e is File) {
      await Directory(p.dirname(dest)).create(recursive: true);
      await e.copy(dest);
      chmodPosix(dest, (await e.stat()).mode & 0x1ff);
    } else if (e is Directory) {
      await Directory(dest).create(recursive: true);
    }
  }
}
