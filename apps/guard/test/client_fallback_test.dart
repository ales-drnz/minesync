// The client's fallback on the process group when the guard reports an end
// but leaves processes behind (it gave up killing them). A shell script
// stands in for the guard: a real guard cannot be made to give up.
@TestOn('linux')
library;

import 'dart:io';

import 'package:minesync_guard/minesync_guard.dart';
import 'package:minesync_guard/src/posix.dart' as px;
import 'package:test/test.dart';

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('ms_guard_fallback'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('S12 guard that gave up: the client stops what is left of its group', () async {
    // the "server" runs in a process group of its own, as under the real
    // guard; the fake guard says so in "started", then on stop reports the
    // end with gaveUp and exits leaving it alive
    final guard = File('${tmp.path}/fake-guard.sh')
      ..writeAsStringSync(r'''#!/bin/sh
setsid sleep 300 </dev/null >/dev/null 2>&1 &
s=$!
echo "{\"t\":\"started\",\"pid\":$s,\"guard\":$s,\"contain\":{}}"
read line
echo "{\"t\":\"exit\",\"code\":null,\"reason\":\"killed\",\"trigger\":\"app\",\"forced\":true,\"gaveUp\":true}"
''');
    final c = await GuardClient.start(
      guard: ['/bin/sh', guard.path],
      executable: 'unused',
      args: const [],
      workDir: tmp.path,
    );
    final server = c.serverPid!;
    addTearDown(() => px.kill(-server, px.sigkill));
    expect(px.posixAlive(server), isTrue);
    await c.stop();
    final e = await c.exit;
    expect(e.reason, GuardExit.killed);
    expect(px.groupMembers(server), isEmpty);
  });
}
