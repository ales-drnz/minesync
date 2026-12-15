// Shared by the check files: one driver per file, skipped outside CI, logs
// copied out after every check so a failure on CI explains itself.
import 'dart:io';

import 'package:ms_e2e/ms_e2e.dart';
import 'package:test/test.dart';

export 'package:ms_e2e/ms_e2e.dart';
export 'package:test/test.dart';

final E2eConfig? config = E2eConfig.fromEnvironment();

/// Null outside CI: every group is then skipped.
final Host? maybeHost = config == null ? null : hostFor(config!);
Host get host => maybeHost!;

/// A group of checks that run in order on one installation, installed fresh
/// before the first.
void e2eGroup(String name, void Function() body) {
  group(name, skip: config == null ? skipReason : null, () {
    setUpAll(() async {
      await host.freshInstall();
    });
    tearDown(() async {
      await host.collect(_slug('$name ${currentTestName ?? ''}'));
    });
    tearDownAll(() async {
      await host.stopAll();
    });
    body();
  });
}

String? currentTestName;

/// A check that also records its name for the evidence folder.
void check(String name, Future<void> Function() body, {Object? skip, Timeout? timeout}) {
  test(name, skip: skip, timeout: timeout ?? const Timeout(Duration(minutes: 5)), () async {
    currentTestName = name;
    await body();
  });
}

String _slug(String s) =>
    s.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');

/// Starts MineSync and waits until [v] has drawn its first frame.
Future<int> startAndWait(String v, {List<String> args = const []}) async {
  // a marker left by an earlier start must not count for this one
  final health = File(host.inst.healthFile(v));
  if (health.existsSync()) health.deleteSync();
  host.markLogs();
  await host.launch(args: args);
  await host.waitHealthy(v);
  return host.waitApp();
}

/// Something worth knowing that is not a pass or fail (focus on a runner):
/// printed and kept in notes.txt next to the logs.
void note(String s) {
  stdout.writeln(s);
  File(
    '${config!.out}${Platform.pathSeparator}notes.txt',
  ).writeAsStringSync('$s\n', mode: FileMode.append);
}
