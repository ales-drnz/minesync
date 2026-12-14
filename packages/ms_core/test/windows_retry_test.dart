import 'dart:io';

import 'package:ms_core/ms_core.dart';
import 'package:test/test.dart';

FileSystemException _err(int code) =>
    FileSystemException('Cannot rename file', 'x', OSError('Accesso negato', code));

void main() {
  const fast = [Duration.zero, Duration.zero, Duration.zero];

  test('Windows: access denied or file in use is retried until it works', () async {
    for (final code in [5, 32, 33]) {
      var calls = 0;
      final r = await retryOnWindowsLock(
        () async {
          if (++calls < 3) throw _err(code);
          return 'ok';
        },
        windows: true,
        delays: fast,
      );
      expect((r, calls), ('ok', 3), reason: '$code');
    }
  });

  test('Windows: after the last wait the error reaches the caller', () async {
    var calls = 0;
    await expectLater(
      retryOnWindowsLock<void>(
        () async {
          calls++;
          throw _err(5);
        },
        windows: true,
        delays: fast,
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(calls, fast.length + 1);
  });

  test('other errors and other systems: no new attempt', () async {
    var calls = 0;
    await expectLater(
      retryOnWindowsLock<void>(
        () async {
          calls++;
          throw _err(2); // file not found
        },
        windows: true,
        delays: fast,
      ),
      throwsA(isA<FileSystemException>()),
    );
    await expectLater(
      retryOnWindowsLock<void>(
        () async {
          calls++;
          throw _err(5);
        },
        windows: false,
        delays: fast,
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(calls, 2);
  });

  test('synchronous version: same behaviour', () {
    var calls = 0;
    final r = retryOnWindowsLockSync(
      () {
        if (++calls < 2) throw _err(32);
        return 1;
      },
      windows: true,
      delays: fast,
    );
    expect((r, calls), (1, 2));
  });

  test('real rename: the file arrives at the final name', () async {
    final d = Directory.systemTemp.createTempSync('ms-rename');
    addTearDown(() => d.deleteSync(recursive: true));
    final f = File('${d.path}/a.part')..writeAsStringSync('x');
    await renameRetrying(f, '${d.path}/a');
    expect(File('${d.path}/a').readAsStringSync(), 'x');
    expect(f.existsSync(), isFalse);
  });
}
