// What a server on this PC shows of itself: local folder, transfers, outcome of
// the last operation, differences between versions.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:ms_protocol/ms_protocol.dart';

/// What is in a local folder.
final class LocalScan {
  const LocalScan({this.exists = false, this.layout, this.mods = 0});

  /// The folder exists.
  final bool exists;

  /// Minecraft server found (null if the folder does not exist).
  final ServerLayout? layout;

  /// Number of mods (jars in `mods/`).
  final int mods;
}

/// Reads from the PC (file system, Java, file manager), off the UI thread.
/// Replaceable in tests.
class LocalProbe {
  const LocalProbe();

  /// Snapshots the folder [folder] in an isolate.
  Future<LocalScan> scan(String folder) => Isolate.run(() => scanFolder(folder));

  /// Space of the disk that will host [path].
  Future<DiskSpace?> disk(String path) => Isolate.run(() => diskOf(path));

  /// Installed Java runtimes (and those inside [serverRoot]).
  Future<List<JavaRuntime>> java({String? serverRoot}) =>
      Isolate.run(() => findJavaRuntimes(serverRoot: serverRoot));

  /// Opens [folder] in the system file manager.
  Future<void> openFolder(String folder) async {
    final (cmd, args) = Platform.isWindows
        ? ('explorer', [folder])
        : Platform.isMacOS
        ? ('open', [folder])
        : ('xdg-open', [folder]);
    await Process.start(cmd, args, mode: ProcessStartMode.detached);
  }

  /// Synchronous read of [folder] (runs inside the isolate).
  static LocalScan scanFolder(String folder) {
    final exists = Directory(folder).existsSync();
    if (!exists) return const LocalScan();
    final layout = detectServer(folder);
    var mods = 0;
    final modsDir = Directory('${layout.workDir}${Platform.pathSeparator}mods');
    if (modsDir.existsSync()) {
      for (final e in modsDir.listSync(followLinks: false)) {
        if (e is File && e.path.toLowerCase().endsWith('.jar')) mods++;
      }
    }
    return LocalScan(exists: true, layout: layout, mods: mods);
  }

  /// Space of the volume of [path], climbing to the first existing folder.
  static DiskSpace? diskOf(String path) {
    var d = Directory(path).absolute;
    for (var i = 0; i < 64 && !d.existsSync(); i++) {
      final up = d.parent;
      if (up.path == d.path) break;
      d = up;
    }
    try {
      return diskSpace(d.path);
    } on Object {
      return null;
    }
  }
}

/// Operation on a local copy.
enum SpaceOp { pull, push, verify }

/// Progress of an operation in progress.
@immutable
final class Transfer {
  const Transfer({
    required this.op,
    required this.phase,
    this.done = 0,
    this.total = 0,
    this.files = 0,
    this.totalFiles = 0,
    this.bytesPerSecond,
    this.background = false,
    this.target,
  });

  final SpaceOp op;

  /// `start`, `scan`, `download`, `upload`, `commit`, `verify`.
  final String phase;
  final int done;
  final int total;
  final int files;
  final int totalFiles;

  /// Recent average speed, null until known.
  final double? bytesPerSecond;

  /// Automatic prefetch (nobody is waiting for it).
  final bool background;

  /// Version being downloaded, if known.
  final int? target;

  /// Completed fraction (0..1), null if indeterminate.
  double? get fraction => total > 0 ? (done / total).clamp(0.0, 1.0) : null;

  /// Remaining time, if it can be estimated.
  Duration? get eta {
    final v = bytesPerSecond;
    if (v == null || v <= 0 || total <= 0) return null;
    return Duration(milliseconds: ((total - done).clamp(0, total) / v * 1000).round());
  }
}

/// Outcome of the last operation, shown until the user dismisses it.
sealed class SpaceOutcome {
  const SpaceOutcome();
}

final class PullDone extends SpaceOutcome {
  const PullDone(this.result, {this.background = false});
  final PullResult result;
  final bool background;
}

final class PushDone extends SpaceOutcome {
  const PushDone(this.result);
  final PushResult result;
}

final class VerifyDone extends SpaceOutcome {
  const VerifyDone(this.files, this.diff);

  /// Files checked.
  final int files;

  /// Differences from the last sync (empty if all is fine).
  final ManifestDiff diff;
}

final class OpFailed extends SpaceOutcome {
  const OpFailed(this.op, this.error, {this.background = false});
  final SpaceOp op;

  /// [SyncException], [HubUnreachable], [ApiError] or other.
  final Object error;
  final bool background;
}

/// What the local copy lacks to reach the hub head.
@immutable
final class PendingDownload {
  const PendingDownload({required this.files});

  final int files;
}

/// Differences of a version compared to the one it starts from.
@immutable
final class GenerationDiff {
  const GenerationDiff({
    required this.parent,
    required this.added,
    required this.changed,
    required this.removed,
  });

  final int parent;

  /// Path -> size (for removed files, the size they had).
  final List<(String, int)> added;
  final List<(String, int)> changed;
  final List<(String, int)> removed;
}
