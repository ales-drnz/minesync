// Cleanup of the tests' temporary folders.
import 'dart:io';

/// Deletes [dir] and what it contains. On Windows a process just closed
/// (hub, guard, fake server) may keep a file open for a few moments: it
/// retries a bit and then gives up, because a leftover temporary folder is
/// not a test error.
Future<void> deleteQuietly(Directory dir) async {
  for (var i = 0; i < 10; i++) {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }
}
