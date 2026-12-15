// Layout of the install folder and persistent state.
//
//   <root>/
//     state.json              state (written only with writeAtomic, under
//                             state.lock)
//     state.lock              lock between launcher and app (read-modify-write)
//     launcher.lock           a single launcher instance that supervises
//     launcher.log            launcher journal (rotated)
//     versions/<v>/           full app + .manifest.json
//     versions/<v>.partial/   extraction or copy in progress (never started,
//                             cleaned up)
//     downloads/              archives being downloaded (*.part)
//     run/healthy-<v>         marker written by the app when it started well
//
// Where <root> lives depends on the system: see layout.dart.
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:path/path.dart' as p;

import 'fsutil.dart';
import 'semver.dart';

/// Exit code with which the app asks the launcher to restart it right away
/// (it prepared an update). EX_TEMPFAIL from sysexits.h.
const exitRestart = 75;

/// Exit code of an app that found another active instance and passed it the
/// request: not a crash, and during a trial it does not count as an attempt.
const exitSecondary = 76;

/// Description of an exit code for the log: native crashes on Windows
/// (NTSTATUS) and signals on Linux and macOS.
String describeExit(int code) {
  final u = code & 0xFFFFFFFF;
  final known = {
    0xC0000005: 'access violation (native crash)',
    0xC0000409: 'stack buffer overrun (native crash)',
    0xC00000FD: 'stack overflow (native crash)',
    0xC0000374: 'heap corruption (native crash)',
    0xC0000135: 'DLL missing',
    0xC0000142: 'DLL not initialized',
    0xC000013A: 'interrupted (Ctrl+C or session shutdown)',
    0x40010004: 'terminated by the system',
  };
  final k = known[u];
  if (k != null) return '$code (0x${u.toRadixString(16).toUpperCase()}: $k)';
  if (code < 0 && code > -64) return '$code (signal ${-code})';
  return switch (code) {
    0 => '0 (normal exit)',
    1 => '1 (error, see app.log)',
    exitRestart => '$exitRestart (restart for update)',
    exitSecondary => '$exitSecondary (already running: request passed on)',
    77 => '77 (already running but the other instance does not respond)',
    255 => '255 (unhandled exception)',
    _ => '$code',
  };
}

/// Start attempts granted to a new version before rollback.
const maxTrialAttempts = 2;

/// Name of the manifest copied into every version folder.
const versionManifestName = '.manifest.json';

/// Platform in the manifest format: linux-x64, windows-x64, macos-arm64…
String currentPlatform() => Abi.current().toString().replaceAll('_', '-');

final class InstallState {
  InstallState({
    this.current,
    this.previous,
    this.pending,
    this.pendingAttempts = 0,
    List<String>? bad,
  }) : bad = bad ?? [];

  factory InstallState.fromJson(Map<String, Object?> j) => InstallState(
    current: j['current'] as String?,
    previous: j['previous'] as String?,
    pending: j['pending'] as String?,
    pendingAttempts: (j['pendingAttempts'] as int?) ?? 0,
    bad: [...(j['bad'] as List<Object?>? ?? const []).cast<String>()],
  );

  /// Last version confirmed healthy.
  String? current;

  /// The one before it, kept for rollback.
  String? previous;

  /// Extracted and ready, not yet confirmed.
  String? pending;

  /// Start attempts of the pending version (persisted BEFORE starting it).
  int pendingAttempts;

  /// Versions that failed: never installed again.
  List<String> bad;

  Map<String, Object?> toJson() => {
    'schema': 1,
    'current': current,
    'previous': previous,
    'pending': pending,
    'pendingAttempts': pendingAttempts,
    'bad': bad,
  };
}

final class Install {
  Install(this.root);

  final String root;

  String get statePath => p.join(root, 'state.json');
  String get versionsDir => p.join(root, 'versions');
  String get downloadsDir => p.join(root, 'downloads');
  String get runDir => p.join(root, 'run');
  String versionDir(String v) => p.join(versionsDir, v);
  String healthFile(String v) => p.join(runDir, 'healthy-$v');

  /// Written by the app as soon as its code runs: the process is past the
  /// loader and the antivirus scan, the first phase of a trial.
  String startedFile(String v) => p.join(runDir, 'started-$v');

  /// State on disk. An unreadable file (should not happen: it is written
  /// atomically) counts as an empty state: the launcher readopts the versions
  /// present instead of being left unstartable.
  Future<InstallState> readState() async {
    final f = File(statePath);
    if (!await f.exists()) return InstallState();
    try {
      final j = jsonDecode(await f.readAsString());
      if (j is Map) return InstallState.fromJson(j.cast<String, Object?>());
    } on FormatException {
      // falls through
    } on TypeError {
      // same: fields of the wrong type
    }
    return InstallState();
  }

  Future<void> writeState(InstallState s) =>
      writeAtomic(statePath, utf8.encode(const JsonEncoder.withIndent('  ').convert(s.toJson())));

  /// Read-modify-write of the state under a file lock (exclusive across
  /// processes too: fcntl on POSIX, LockFileEx on Windows).
  Future<T> withState<T>(Future<T> Function(InstallState s) fn) async {
    await Directory(root).create(recursive: true);
    final lock = await File(p.join(root, 'state.lock')).open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.blockingExclusive);
      return await fn(await readState());
    } finally {
      await lock.close(); // also releases the lock
    }
  }

  /// Manifest copied into the folder of [dir] (a version), or null.
  static Future<Map<String, Object?>?> readVersionManifest(String dir) async {
    try {
      final j = jsonDecode(await File(p.join(dir, versionManifestName)).readAsString());
      return j is Map ? j.cast<String, Object?>() : null;
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// Entrypoint of version [v] read from the manifest copied in its folder.
  Future<String> entrypoint(String v) async {
    final m = await readVersionManifest(versionDir(v));
    final e = m?['entrypoint'];
    if (e is! String) throw StateError('manifest of version $v unreadable');
    return p.joinAll([versionDir(v), ...e.split('/')]);
  }

  /// Complete versions present in versions/ (with manifest and version
  /// matching the folder name), newest first.
  Future<List<String>> installedVersions() async {
    final d = Directory(versionsDir);
    if (!await d.exists()) return const [];
    final out = <String>[];
    await for (final e in d.list(followLinks: false)) {
      if (e is! Directory) continue;
      final name = p.basename(e.path);
      if (SemVer.tryParse(name) == null) continue; // .partial and leftovers
      final m = await readVersionManifest(e.path);
      if (m?['version'] == name) out.add(name);
    }
    out.sort((a, b) => SemVer.tryParse(b)!.compareTo(SemVer.tryParse(a)!));
    return out;
  }

  /// Removes versions no longer referenced (keeps current, previous,
  /// pending), .partial extractions and leftover downloads. Best effort: on
  /// Windows a folder with a running exe cannot be deleted and is retried on
  /// the next round.
  ///
  /// Runs under update.lock (non-blocking): if the app is downloading or
  /// extracting an update right now, the cleanup is skipped.
  Future<List<String>> cleanup(InstallState s) async {
    final lock = await tryUpdateLock();
    if (lock == null) return const [];
    try {
      return await _cleanupLocked(s);
    } finally {
      await lock.close();
    }
  }

  /// Exclusive non-blocking lock on the update area (downloads/,
  /// versions/*.partial). null if someone else already holds it.
  Future<RandomAccessFile?> tryUpdateLock() async {
    await Directory(root).create(recursive: true);
    final raf = await File(p.join(root, 'update.lock')).open(mode: FileMode.append);
    try {
      await raf.lock(FileLock.exclusive);
      return raf;
    } on FileSystemException {
      await raf.close();
      return null;
    }
  }

  Future<List<String>> _cleanupLocked(InstallState s) async {
    final keep = {s.current, s.previous, s.pending}.whereType<String>().toSet();
    final removed = <String>[];
    final vd = Directory(versionsDir);
    if (await vd.exists()) {
      await for (final e in vd.list(followLinks: false)) {
        final name = p.basename(e.path);
        if (keep.contains(name)) continue;
        if (await rmrf(e.path)) removed.add(name);
      }
    }
    await rmrf(downloadsDir);
    final rd = Directory(runDir);
    if (await rd.exists()) {
      await for (final e in rd.list()) {
        final name = p.basename(e.path);
        if (!name.startsWith('healthy-')) continue;
        if (!keep.contains(name.substring('healthy-'.length))) await rmrf(e.path);
      }
    }
    return removed;
  }
}
