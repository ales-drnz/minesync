// The server's tree as seen by the guard: containment of descendants, list
// of members still alive, kill of the whole tree and a check that the parent
// (the app) is still alive.
import 'dart:io';

import 'posix.dart' as px;
import 'windows.dart' as win;

/// Alive = exists and is not a zombie, on any system.
bool processAlive(int pid) => Platform.isWindows ? win.winAlive(pid) : px.posixAlive(pid);

abstract interface class ProcessTree {
  factory ProcessTree() => Platform.isWindows ? _WindowsTree() : _PosixTree();

  /// To call before starting the server. Returns a readable diagnostic of
  /// what it managed to enable.
  Map<String, Object?> contain({required bool selfPdeathsig});

  /// Processes of the tree still alive, excluding the guard.
  List<int> members();

  /// Immediate kill (SIGKILL / TerminateProcess) of all members.
  void killAll();

  /// Registers the parent; false if it is already dead.
  bool watchParent(int? parentPid);

  bool parentAlive();
}

final class _PosixTree implements ProcessTree {
  final int _self = pid;
  bool _ownGroup = false;
  int _ppid0 = -1;

  @override
  Map<String, Object?> contain({required bool selfPdeathsig}) {
    // Own process group: the server (and the script's java child) inherits
    // it, so the tree can be hit even after sh dies, and the app can stop the
    // group if the guard dies.
    _ownGroup = px.setpgid(0, 0) == 0 && px.getpgrp() == _self;
    var subreaper = false, pdeath = false;
    if (Platform.isLinux) {
      // Orphaned grandchildren (sh dead, processes detached with setsid) are
      // reattached to the guard instead of init/systemd.
      subreaper = px.prctl(px.prSetChildSubreaper, 1, 0, 0, 0) == 0;
      if (selfPdeathsig) {
        // Immediate notice of the app's death. SIGUSR2 and not SIGTERM, to
        // tell it from a real SIGTERM and discard the spurious one (only the
        // thread that created us dies: getppid does not change).
        pdeath = px.prctl(px.prSetPdeathsig, px.sigusr2, 0, 0, 0) == 0;
      }
    }
    return {'ownGroup': _ownGroup, 'subreaper': subreaper, 'selfPdeathsig': pdeath};
  }

  @override
  List<int> members() {
    final kids = <int, List<int>>{};
    final live = <int>{};
    final result = <int>{};
    for (final r in px.listProcesses()) {
      if (r.zombie) continue;
      live.add(r.pid);
      (kids[r.ppid] ??= []).add(r.pid);
      if (_ownGroup && r.pgid == _self && r.pid != _self) result.add(r.pid);
    }
    // descendants by ppid: with the subreaper this includes those who left
    // the group
    final todo = [...?kids[_self]];
    while (todo.isNotEmpty) {
      final p = todo.removeLast();
      if (result.add(p)) todo.addAll(kids[p] ?? const []);
    }
    result.remove(_self);
    return result.where(live.contains).toList();
  }

  @override
  void killAll() {
    for (final p in members()) {
      px.kill(p, px.sigkill);
    }
  }

  @override
  bool watchParent(int? parentPid) {
    _ppid0 = px.getppid();
    // if the app died before the guard started, getppid has already changed
    if (parentPid != null && parentPid != _ppid0) return false;
    return parentAlive();
  }

  // When the parent dies getppid becomes 1 or the nearest subreaper (for
  // example systemd --user): comparing with the initial value is enough.
  @override
  bool parentAlive() => px.getppid() == _ppid0;
}

final class _WindowsTree implements ProcessTree {
  final int _self = pid;
  int _job = 0;
  int _parent = 0;

  @override
  Map<String, Object?> contain({required bool selfPdeathsig}) {
    _job = win.createKillOnCloseJobForSelf();
    return {'job': _job != 0};
  }

  @override
  List<int> members() {
    if (_job == 0) return const [];
    return win.jobPids(_job).where((p) => p != _self && win.winAlive(p)).toList();
  }

  @override
  void killAll() {
    for (final p in members()) {
      win.winTerminate(p);
    }
  }

  @override
  bool watchParent(int? parentPid) {
    if (parentPid == null) return true;
    _parent = win.openProcess(win.synchronize, 0, parentPid);
    // not openable = already dead (same user, no permission problems)
    if (_parent == 0) return false;
    return parentAlive();
  }

  @override
  bool parentAlive() => _parent == 0 || win.waitForSingleObject(_parent, 0) != win.waitObject0;
}
