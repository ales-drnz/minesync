// The guard's PID file: while the server runs, the guard records itself, the
// server and the app that started it (--pid-file); it removes the file once
// the whole tree is gone. A file still there with something alive behind it
// means a server from an earlier session is still running in that folder:
// the app died and its guard is still stopping it, or (POSIX) the guard died
// too and the server was left orphaned. Starting a second server on the same
// world would have two processes writing it.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'posix.dart' as px;
import 'process_tree.dart';

/// Contents of the guard's PID file.
final class GuardPidFile {
  const GuardPidFile({required this.guard, required this.server, this.app});

  /// The guard: on POSIX also the id of the process group of the tree.
  final int guard;

  /// The process the guard started (the script or java).
  final int server;

  /// The app that started the guard, if known.
  final int? app;

  /// Reads [path]; null if missing or unreadable.
  static GuardPidFile? read(String path) {
    try {
      final j = jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
      return GuardPidFile(
        guard: j['guard']! as int,
        server: j['server']! as int,
        app: j['app'] as int?,
      );
    } on Object {
      return null;
    }
  }

  /// Writes [path] through a temporary file and a rename.
  void write(String path) {
    final f = File(path);
    f.parent.createSync(recursive: true);
    final tmp = File('$path.tmp')
      ..writeAsStringSync(jsonEncode({'guard': guard, 'server': server, 'app': ?app}));
    tmp.renameSync(path);
  }

  /// Something of that session is still alive. On POSIX any live member of
  /// the guard's process group (the group outlives the guard; its id is not
  /// reused while it has members, so a stale file never matches a stranger).
  /// On Windows the job object takes the tree with the guard, so the guard
  /// and the server must both be alive (a reused id for both is unlikely).
  bool get alive => Platform.isWindows
      ? processAlive(guard) && processAlive(server)
      : px.groupMembers(guard).isNotEmpty;
}

/// How [settleEarlierServer] found the folder.
enum EarlierServer {
  /// Nothing alive: the way is clear (a stale file is removed).
  none,

  /// A server left orphaned by a dead guard (POSIX) was stopped.
  stopped,

  /// Still running: the app of that session is alive (another session is
  /// using the folder), or its guard is still stopping the server after
  /// [settleEarlierServer]'s wait.
  running,
}

/// Before a new session in the folder of [pidFile]: checks for a server of
/// an earlier session still alive and settles it.
///
/// - the guard is alive and so is its app: another session (for example the
///   command line) is playing in this folder: [EarlierServer.running] at
///   once, nothing is touched;
/// - the guard is alive and its app is not: the guard is already stopping
///   the server (clean stop, then kill after its grace): it is waited for,
///   up to [wait];
/// - (POSIX) the guard is dead and its group is not: nobody will stop it.
///   SIGTERM to the group (for the JVM a shutdown with a save), SIGKILL
///   after [wait].
Future<EarlierServer> settleEarlierServer(
  String pidFile, {
  Duration wait = const Duration(seconds: 90),
  Duration poll = const Duration(milliseconds: 200),
}) async {
  final f = GuardPidFile.read(pidFile);
  if (f == null || !f.alive) {
    _remove(pidFile);
    return EarlierServer.none;
  }
  final app = f.app;
  final guardAlive = processAlive(f.guard);
  if (guardAlive && app != null && processAlive(app)) return EarlierServer.running;
  final orphan = !guardAlive && !Platform.isWindows;
  if (orphan) px.kill(-f.guard, px.sigterm);
  Future<bool> gone(Duration within) async {
    final end = DateTime.now().add(within);
    while (f.alive) {
      if (DateTime.now().isAfter(end)) return false;
      await Future<void>.delayed(poll);
    }
    return true;
  }

  if (await gone(wait)) {
    _remove(pidFile);
    return orphan ? EarlierServer.stopped : EarlierServer.none;
  }
  if (!orphan) return EarlierServer.running;
  px.kill(-f.guard, px.sigkill);
  if (!await gone(const Duration(seconds: 5))) return EarlierServer.running;
  _remove(pidFile);
  return EarlierServer.stopped;
}

void _remove(String path) {
  try {
    File(path).deleteSync();
  } on FileSystemException {
    // not there
  }
}
