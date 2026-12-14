// Fake PC probes and a fixed clock for the server screen tests: no file
// system, no real Java, times in UTC.
import 'package:flutter/foundation.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:minesync_desktop/src/state/space_state.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_minecraft/ms_minecraft.dart';

/// The "now" instant of the sample data.
final sampleNow = DateTime.utc(2026, 11, 22, 18, 4);

const sampleJavas = [
  JavaRuntime(path: '/usr/lib/jvm/java-21/bin/java', major: 21, version: '21.0.5', bits: 64),
  JavaRuntime(path: '/usr/lib/jvm/java-17/bin/java', major: 17, version: '17.0.13', bits: 64),
];

/// Probes that answer right away with fixed data.
class FakeLocalProbe extends LocalProbe {
  const FakeLocalProbe({this.free = 212 << 30, this.javas = sampleJavas, this.scans = const {}});

  final int free;
  final List<JavaRuntime> javas;

  /// Folder → content; the others are reported as absent.
  final Map<String, LocalScan> scans;

  @override
  Future<LocalScan> scan(String folder) =>
      SynchronousFuture(scans[folder] ?? LocalScan(disk: DiskSpace(free, 1000 << 30)));

  @override
  Future<DiskSpace?> disk(String path) => SynchronousFuture(DiskSpace(free, 1000 << 30));

  @override
  Future<List<JavaRuntime>> java({String? serverRoot}) => SynchronousFuture(javas);

  @override
  Future<void> openFolder(String folder) => SynchronousFuture(null);
}

/// Makes the clock and probes of [s] deterministic.
void useFakes(AppState s, {LocalProbe probe = const FakeLocalProbe()}) {
  s
    ..localProbe = probe
    ..now = (() => sampleNow)
    ..localTime = ((ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true));
}
