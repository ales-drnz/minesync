// The console of a real process, through the guard, as the app receives it.
import 'dart:async';
import 'dart:io';

import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:ms_session/ms_session.dart';
import 'package:test/test.dart';

void main() {
  test('B-SESSION-16 an over-long line is truncated and the next one is intact', () async {
    final dir = Directory.systemTemp.createTempSync('ms_session_guard');
    addTearDown(() => dir.deleteSync(recursive: true));
    final dart = Platform.resolvedExecutable;
    final bin = Directory.current.uri.resolve('../../apps/guard/bin/').toFilePath();
    final server = await GuardServerProcess.start(
      [dart, '${bin}minesync_guard.dart'],
      LaunchCommand(
        executable: dart,
        args: ['${bin}fake_minecraft.dart', '--stop-ms', '0'],
        workDir: dir.path,
      ),
    );
    final lines = <String>[];
    final flooded = Completer<void>();
    final read = server.lines.forEach((l) {
      lines.add(l.text);
      if (l.text.endsWith('FLOOD-END')) flooded.complete();
    });
    await server.send('fake:flood 1');
    await flooded.future;
    await server.stop();
    await read;

    final i = lines.indexWhere((l) => l.startsWith('xxx'));
    // compared as a boolean: a failure must not print the line
    expect(lines[i] == '${'x' * maxConsoleLine}$truncatedMarker', isTrue);
    expect(lines[i + 1], endsWith('FLOOD-END'));
    expect(lines.map(parseConsoleLine), contains(const ServerStarted()));
    expect(GuardServerProcess.isClean(await server.exit), isTrue);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
