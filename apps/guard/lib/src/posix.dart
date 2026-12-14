// libc calls via FFI for Linux and macOS, and the process table.
// Dart top-level variables are lazy: importing this file on Windows does no
// harm as long as nothing is called.
import 'dart:ffi';
import 'dart:io';

final DynamicLibrary _libc = DynamicLibrary.process();

final int Function() getppid = _libc.lookupFunction<Int32 Function(), int Function()>('getppid');
final int Function() getpgrp = _libc.lookupFunction<Int32 Function(), int Function()>('getpgrp');
final int Function(int, int) setpgid = _libc
    .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>('setpgid');
final int Function(int, int) kill = _libc
    .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>('kill');

// prctl is variadic and must be declared as such (on arm64 the calling
// convention differs from that of a normal function).
final int Function(int, int, int, int, int) prctl = _libc
    .lookupFunction<
      Int32 Function(Int32, VarArgs<(UintPtr, UintPtr, UintPtr, UintPtr)>),
      int Function(int, int, int, int, int)
    >('prctl');

const int sigterm = 15;
const int sigkill = 9;

/// SIGUSR2: the number differs between Linux and macOS.
int get sigusr2 => Platform.isMacOS ? 31 : 12;

const int prSetPdeathsig = 1;
const int prSetChildSubreaper = 36;

/// One row of the process table.
final class ProcRow {
  const ProcRow(this.pid, this.ppid, this.pgid, this.zombie, [this.args = '']);
  final int pid;
  final int ppid;
  final int pgid;
  final bool zombie;

  /// Command line (only if requested).
  final String args;
}

/// Process table: /proc on Linux, `ps` on macOS.
List<ProcRow> listProcesses({bool withArgs = false}) {
  if (Platform.isLinux) return _listProc(withArgs);
  // `ucomm` (executable name, no spaces) is used to recognise the `ps`
  // launched here: it is our child and in our group, and without discarding
  // it the guard would always see a live member and never finish.
  final r = Process.runSync('ps', [
    '-A',
    '-o',
    withArgs ? 'pid=,ppid=,pgid=,stat=,ucomm=,command=' : 'pid=,ppid=,pgid=,stat=,ucomm=',
  ]);
  final self = pid;
  final out = <ProcRow>[];
  for (final line in (r.stdout as String).split('\n')) {
    final f = line.trim().split(RegExp(r'\s+'));
    if (f.length < 5) continue;
    final p = int.tryParse(f[0]);
    final ppid = int.tryParse(f[1]);
    final pgid = int.tryParse(f[2]);
    if (p == null || ppid == null || pgid == null) continue;
    if (ppid == self && f[4] == 'ps') continue;
    out.add(ProcRow(p, ppid, pgid, f[3].startsWith('Z'), withArgs ? f.sublist(5).join(' ') : ''));
  }
  return out;
}

List<ProcRow> _listProc(bool withArgs) {
  final out = <ProcRow>[];
  for (final e in Directory('/proc').listSync(followLinks: false)) {
    final p = int.tryParse(e.path.substring(6));
    if (p == null) continue;
    final row = readProcStat(p, withArgs: withArgs);
    if (row != null) out.add(row);
  }
  return out;
}

/// Reads `/proc/<pid>/stat` (Linux only); null if the process is gone.
ProcRow? readProcStat(int p, {bool withArgs = false}) {
  try {
    final s = File('/proc/$p/stat').readAsStringSync();
    // the name in parentheses may contain spaces: start from the last ')'
    final f = s.substring(s.lastIndexOf(')') + 2).split(' ');
    var args = '';
    if (withArgs) {
      args = File('/proc/$p/cmdline').readAsStringSync().replaceAll('\u0000', ' ');
    }
    return ProcRow(p, int.parse(f[1]), int.parse(f[2]), f[0] == 'Z', args);
  } on Object {
    return null;
  }
}

/// Alive = exists and is not a zombie.
bool posixAlive(int p) {
  if (Platform.isLinux) {
    final r = readProcStat(p);
    return r != null && !r.zombie;
  }
  final r = Process.runSync('ps', ['-o', 'stat=', '-p', '$p']);
  final st = (r.stdout as String).trim();
  return st.isNotEmpty && !st.startsWith('Z');
}

/// Live (non-zombie) members of process group [pgid].
List<int> groupMembers(int pgid) => [
  for (final r in listProcesses())
    if (r.pgid == pgid && !r.zombie) r.pid,
];
