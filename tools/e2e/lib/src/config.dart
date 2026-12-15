// Where the packages under test are and where the evidence goes. The checks
// run only when MINESYNC_E2E_DIST names a folder of built packages (CI):
// they install MineSync for the current user and open its windows, which
// must never happen on a developer's machine by accident.
import 'dart:io';

import 'package:path/path.dart' as p;

/// Why the checks are skipped outside CI.
const skipReason =
    'end-to-end checks install MineSync and open windows: they run only in CI, '
    'with MINESYNC_E2E_DIST set to a folder of built packages';

final class E2eConfig {
  E2eConfig._(this.dist, this.out, this.version, this.repo);

  /// Folder with the packages of one platform (the CI `package` artifact).
  final String dist;

  /// Folder for logs, setup logs and screenshots, uploaded by CI.
  final String out;

  /// Version of the packages (`VERSION` at the repository root).
  final String version;

  /// Repository root.
  final String repo;

  /// The configuration, or null when the checks must not run.
  static E2eConfig? fromEnvironment() {
    final env = Platform.environment;
    final dist = env['MINESYNC_E2E_DIST'];
    if (dist == null || dist.isEmpty) return null;
    final repo = _repoRoot();
    final out = p.absolute(
      env['MINESYNC_E2E_OUT'] ?? p.join(Directory.systemTemp.path, 'minesync-e2e'),
    );
    Directory(out).createSync(recursive: true);
    final version = File(p.join(repo, 'VERSION')).readAsStringSync().trim();
    return E2eConfig._(p.absolute(dist), out, version, repo);
  }

  static String _repoRoot() {
    var d = Directory.current.absolute;
    while (!File(p.join(d.path, 'VERSION')).existsSync()) {
      final up = d.parent;
      if (up.path == d.path) throw StateError('VERSION not found above ${Directory.current.path}');
      d = up;
    }
    return d.path;
  }

  /// The single file in [dist] whose name ends with [suffix].
  String package(String suffix) {
    final found = Directory(
      dist,
    ).listSync().whereType<File>().where((f) => f.path.endsWith(suffix)).toList();
    if (found.length != 1) {
      throw StateError('expected one *$suffix in $dist, found ${found.length}');
    }
    return found.single.path;
  }
}

/// A version above [v] for staged updates: `0.1.8` → `0.1.9-e2e.<n>`.
String laterVersion(String v, int n) {
  final core = v.split('-').first.split('.').map(int.parse).toList();
  return '${core[0]}.${core[1]}.${core[2] + 1}-e2e.$n';
}
