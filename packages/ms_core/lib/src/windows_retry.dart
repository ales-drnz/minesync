// On Windows a freshly written file can stay open for a moment in Windows
// Defender or the indexer: renaming (and deleting) fail with "access
// denied" (5) or "file in use" (32, 33) even if no MineSync program holds
// it. It retries for a few seconds before giving up; on other systems an
// error is an error right away.
import 'dart:async';
import 'dart:io';

/// Waits between attempts: about 3 seconds in all.
const List<Duration> windowsLockDelays = [
  Duration(milliseconds: 50),
  Duration(milliseconds: 100),
  Duration(milliseconds: 200),
  Duration(milliseconds: 400),
  Duration(milliseconds: 800),
  Duration(milliseconds: 1500),
];

/// True for the Windows errors of a file held open by another process:
/// access denied, sharing violation, lock violation.
bool isWindowsLockError(FileSystemException e) {
  final c = e.osError?.errorCode;
  return c == 5 || c == 32 || c == 33;
}

/// Runs [op]; on Windows, if it fails because a file is held open by another
/// process, retries after each wait in [delays].
Future<T> retryOnWindowsLock<T>(
  Future<T> Function() op, {
  bool? windows,
  List<Duration> delays = windowsLockDelays,
}) async {
  final retry = windows ?? Platform.isWindows;
  for (var i = 0; ; i++) {
    try {
      return await op();
    } on FileSystemException catch (e) {
      if (!retry || i >= delays.length || !isWindowsLockError(e)) rethrow;
      await Future<void>.delayed(delays[i]);
    }
  }
}

/// Synchronous version of [retryOnWindowsLock] (waits with [sleep]).
T retryOnWindowsLockSync<T>(
  T Function() op, {
  bool? windows,
  List<Duration> delays = windowsLockDelays,
}) {
  final retry = windows ?? Platform.isWindows;
  for (var i = 0; ; i++) {
    try {
      return op();
    } on FileSystemException catch (e) {
      if (!retry || i >= delays.length || !isWindowsLockError(e)) rethrow;
      sleep(delays[i]);
    }
  }
}

/// Renames [f] to [to], retrying on Windows (see [retryOnWindowsLock]).
Future<File> renameRetrying(File f, String to) => retryOnWindowsLock(() => f.rename(to));

/// Synchronous version of [renameRetrying].
File renameRetryingSync(File f, String to) => retryOnWindowsLockSync(() => f.renameSync(to));
