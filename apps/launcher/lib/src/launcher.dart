// Launcher: the only executable the user starts. Picks the version, starts
// it, watches its first start and rolls back if it does not confirm.
//
// Rules:
//  - if there is a "pending", try it: before starting it, increment and
//    PERSIST pendingAttempts (so a launcher crash or a blackout counts too);
//  - a trial has two phases. The app writes run/started-<v> as soon as its
//    code runs (past the loader and the antivirus scan, which on Windows can
//    take minutes for a new exe), then run/healthy-<v> after the first frame;
//    both hold its own version number. The pending is promoted to current
//    when healthy appears;
//  - the start timeout (180 s) runs until started appears, then the health
//    timeout (60 s) runs from that moment. A timeout kills the app and counts
//    as one attempt, like an exit before healthy: the pending is retried up
//    to maxTrialAttempts and only then goes to "bad" (rollback to current);
//  - exit code 75 from the app = "restart me" (it prepared an update);
//  - after a promotion: cleanup (current + previous are kept) and possibly
//    an update of the launcher itself;
//  - if another launcher already supervises the app, this one starts the
//    current version without touching the state: the app finds the active
//    instance, asks it to show itself and exits at once. If the app became
//    the active instance after all (the other one just closed) and exits
//    with 75, this launcher tries again to become the supervisor;
//  - when nothing can start, the user gets a native dialog pointing to
//    launcher.log instead of nothing at all.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'fsutil.dart';
import 'install.dart';
import 'layout.dart';
import 'native.dart';
import 'semver.dart';

const launcherBuild = int.fromEnvironment('LAUNCHER_BUILD', defaultValue: 1);
const launcherProtocol = 1;

/// Line printed by `--selftest`.
String get selftestLine => 'minesync-launcher build=$launcherBuild protocol=$launcherProtocol';

/// Set by the macOS stub (apps/launcher/macos/MineSync.swift) to its own
/// path when it runs this launcher.
const macStubVar = 'MINESYNC_APP_STUB';

/// The command that starts MineSync, which the app registers for the start
/// at login: the AppImage itself (not the launcher mounted inside it), the
/// stub of MineSync.app (the process LaunchServices knows as the app), or
/// this launcher.
String launcherCommand(Map<String, String> env, String selfPath) {
  for (final k in ['APPIMAGE', macStubVar]) {
    final v = env[k];
    if (v != null && v.isNotEmpty) return v;
  }
  return selfPath;
}

final class Launcher {
  Launcher(
    this.layout, {
    required this.healthTimeout,
    Duration? startTimeout,
    void Function(String)? log,
  }) : inst = Install(layout.root),
       startTimeout = startTimeout ?? healthTimeout * 3,
       _log = log;

  final LauncherLayout layout;
  final Install inst;

  /// From the started marker to the healthy one.
  final Duration healthTimeout;

  /// From the process start to the started marker.
  final Duration startTimeout;
  final void Function(String)? _log;

  /// Written synchronously, line by line: a launcher that dies (an
  /// uncaught error, a kill) keeps every line logged before.
  RandomAccessFile? _logFile;
  RandomAccessFile? _instLock;

  String get selfPath => layout.selfPath;

  /// Whether there is a stdout to write to: the Windows launcher is a GUI
  /// program (see pe.dart) and, started from a shortcut, has none.
  static final bool _console = () {
    try {
      return !Platform.isWindows || stdoutReader() != StdoutReader.nobody;
    } on Object {
      return false;
    }
  }();

  void log(String s) {
    final line = '[launcher b$launcherBuild] $s';
    if (_log != null) return _log(line);
    if (_console) {
      try {
        stdout.writeln(line);
      } on Object {
        // stdout closed: the file remains
      }
    }
    try {
      _logFile?.writeStringSync('${DateTime.now().toIso8601String()} $line\n');
    } on FileSystemException {
      // disk full or file gone: nothing else to do
    }
  }

  Future<int> run(List<String> args) async {
    await Directory(inst.root).create(recursive: true);
    _openLogFile();
    try {
      return await _run(args);
    } on Object catch (e, st) {
      // GUI exe on Windows: without this line an error here vanishes entirely
      log('ERROR: $e\n$st');
      await _fatal('$e');
      return 1;
    } finally {
      await _instLock?.close();
      await _logFile?.close();
    }
  }

  void _openLogFile() {
    if (_log != null) return;
    final f = File(p.join(inst.root, 'launcher.log'));
    try {
      if (f.existsSync() && f.lengthSync() > 1 << 20) f.renameSync('${f.path}.1');
      _logFile = f.openSync(mode: FileMode.append);
    } on FileSystemException {
      _logFile = null;
    }
  }

  Future<int> _run(List<String> args) async {
    log(
      'start: pid $pid, args $args, stdout ${stdoutReader().name}'
      '${Platform.environment.containsKey(macStubVar) ? ', from the MineSync.app stub' : ''}',
    );
    // A single supervising instance: the lock lasts as long as the process.
    final lockPath = p.join(inst.root, 'launcher.lock');
    for (var round = 1; ; round++) {
      final instLock = await File(lockPath).open(mode: FileMode.append);
      try {
        await instLock.lock(FileLock.exclusive);
        _instLock = instLock; // held, open, until the process exits
        break;
      } on FileSystemException {
        await instLock.close();
      }
      final code = await _runSecondary(args);
      // 75 from here: the app was the active instance after all and prepared
      // an update. Nobody else restarts it: become the supervisor if the
      // other launcher is gone, otherwise start it again as before.
      if (code != exitRestart || round >= 3) return code;
      log('the app asks for a restart while another launcher held the lock: retrying');
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    // Leftovers of a launcher update (on Windows the old exe cannot be
    // deleted while it runs: it is done on the next round).
    await rmrf('$selfPath.old');

    while (true) {
      final pick = await _pick();
      if (pick == null) {
        log('no startable version: installation needs repair');
        await _fatal('no startable version');
        return 1;
      }
      final (v, trial) = pick;
      final code = await _runVersion(v, trial, args);
      if (code == null) continue; // rollback done: restart with current
      if (code == exitRestart) {
        log('the app asks for a restart');
        continue;
      }
      return code;
    }
  }

  /// Another launcher already supervises: start the current one without
  /// trials or writes; the app passes the request to the active instance and
  /// exits.
  Future<int> _runSecondary(List<String> args) async {
    final s = await inst.readState();
    for (final v in [s.current, s.previous].whereType<String>()) {
      if (!await Directory(inst.versionDir(v)).exists()) continue;
      log('already running: starting $v to pass it the request');
      final proc = await _start(await inst.entrypoint(v), args, v, {
        ..._appEnv(v, args),
        'MINESYNC_SECONDARY': '1',
      });
      return proc.exitCode;
    }
    log('already running and no current version');
    return 2;
  }

  /// Version to start: (version, isTrial). Updates the state under lock.
  Future<(String, bool)?> _pick() => inst.withState((s) async {
    if (await _adopt(s)) await inst.writeState(s);
    final pend = s.pending;
    if (pend != null) {
      if (!await Directory(inst.versionDir(pend)).exists()) {
        log('pending $pend vanished: discarding it');
        s.pending = null;
      } else if (s.pendingAttempts >= maxTrialAttempts) {
        log('ROLLBACK: $pend ran out of attempts (${s.pendingAttempts})');
        _markBad(s, pend);
      } else {
        s.pendingAttempts++;
        await inst.writeState(s);
        log('trying $pend (attempt ${s.pendingAttempts}/$maxTrialAttempts)');
        return (pend, true);
      }
      await inst.writeState(s);
    }
    for (final v in [s.current, s.previous].whereType<String>()) {
      if (await Directory(inst.versionDir(v)).exists()) return (v, false);
      log('version $v missing');
    }
    return null;
  });

  /// Installs the package's starting version if it is newer than the
  /// current one (new package installed by hand), and readopts the versions
  /// present if the state names no valid one (installer without state.json,
  /// lost state). Returns true if it changed the state.
  Future<bool> _adopt(InstallState s) async {
    var changed = false;
    final boot = layout.bootstrapDir;
    final bm = boot == null ? null : await Install.readVersionManifest(boot);
    final bv = bm?['version'];
    if (bv is String && SemVer.tryParse(bv) != null && !s.bad.contains(bv)) {
      final cur = s.current;
      if (cur == null || isNewer(bv, cur) || !await Directory(inst.versionDir(cur)).exists()) {
        if (!await Directory(inst.versionDir(bv)).exists()) {
          log('installing the package version $bv');
          final partial = '${inst.versionDir(bv)}.partial';
          await rmrf(partial);
          await copyTree(boot!, partial);
          await clearQuarantine(partial, log: log);
          await renameRetry(partial, inst.versionDir(bv), dir: true);
          fsyncDir(inst.versionsDir);
        }
        if (cur != bv) {
          if (cur != null && await Directory(inst.versionDir(cur)).exists()) s.previous = cur;
          s.current = bv;
          changed = true;
        }
        final pend = s.pending;
        if (pend != null && !isNewer(pend, bv)) {
          s.pending = null;
          s.pendingAttempts = 0;
        }
      }
    }
    final cur = s.current;
    if (cur == null || !await Directory(inst.versionDir(cur)).exists()) {
      final ok = (await inst.installedVersions()).where(
        (v) => !s.bad.contains(v) && v != s.pending,
      );
      if (ok.isNotEmpty && ok.first != cur) {
        log('adopting the installed version ${ok.first}');
        s.current = ok.first;
        if (s.previous == ok.first) s.previous = null;
        changed = true;
      }
    }
    return changed;
  }

  void _markBad(InstallState s, String v) {
    if (!s.bad.contains(v)) s.bad.add(v);
    s.pending = null;
    s.pendingAttempts = 0;
  }

  /// Native dialog for the errors that leave no window: the user must know
  /// MineSync did not start and where the details are.
  Future<void> _fatal(String detail) async {
    final it = Platform.localeName.toLowerCase().startsWith('it');
    final logPath = p.join(inst.root, 'launcher.log');
    final outcome = await showFatalError(
      'MineSync',
      it
          ? 'MineSync non è riuscito ad avviarsi ($detail).\n\n'
                'Reinstallalo dal sito; i dettagli sono in $logPath.'
          : 'MineSync could not start ($detail).\n\n'
                'Reinstall it from the website; the details are in $logPath.',
    );
    log(outcome);
  }

  /// Environment for the app: where the installation is, which version it
  /// is, which command to register for startup with the system (the AppImage
  /// itself, not the launcher mounted inside it). Arguments also go through
  /// the environment: on macOS the Flutter runner does not forward them to
  /// main().
  Map<String, String> _appEnv(String v, List<String> args) => {
    'MINESYNC_ROOT': inst.root,
    'MINESYNC_VERSION': v,
    'MINESYNC_LAUNCHER': launcherCommand(Platform.environment, selfPath),
    if (args.contains('--autostart')) 'MINESYNC_AUTOSTART': '1',
  };

  Future<Process> _start(String exe, List<String> args, String v, Map<String, String> env) async {
    // Started by a click, this process may bring windows to the front; the
    // app (a new window, or the running one a second instance asks to show
    // itself) may not. Pass the right on, or Windows only flashes the button.
    allowSetForegroundWindow(asfwAny);
    try {
      return await Process.start(
        exe,
        args,
        workingDirectory: inst.versionDir(v),
        mode: ProcessStartMode.inheritStdio,
        environment: env,
      );
    } on ProcessException catch (e) {
      // Windows with the GUI subsystem: no console to inherit.
      log('start with inherited stdio failed ($e): using pipes');
      final proc = await Process.start(
        exe,
        args,
        workingDirectory: inst.versionDir(v),
        environment: env,
      );
      unawaited(proc.stdout.drain<void>());
      unawaited(proc.stderr.drain<void>());
      return proc;
    }
  }

  /// Starts [v]. Returns the app's exit code, or null if there was a
  /// rollback and what to start must be chosen again.
  Future<int?> _runVersion(String v, bool trial, List<String> args) async {
    final health = inst.healthFile(v);
    final started = inst.startedFile(v);
    await Directory(inst.runDir).create(recursive: true);
    await rmrf(health);
    await rmrf(started);
    final Process proc;
    try {
      proc = await _start(await inst.entrypoint(v), args, v, {
        ..._appEnv(v, args),
        'MINESYNC_HEALTH_FILE': health,
        'MINESYNC_STARTED_FILE': started,
        'MINESYNC_TRIAL': trial ? '1' : '0',
      });
    } on Object catch (e) {
      // Executable missing or not startable: for a trial it counts as a crash
      // (the next round retries or rolls back), for the current version we
      // move on to the previous one.
      log('$v does not start: $e');
      if (trial) return null;
      final moved = await inst.withState((s) async {
        if (s.current != v || s.previous == null) return false;
        s.current = s.previous;
        s.previous = null;
        if (!s.bad.contains(v)) s.bad.add(v);
        await inst.writeState(s);
        return true;
      });
      if (moved) return null;
      // No version to fall back to: it stays current (marking the only one
      // bad would leave nothing to start even once the cause is gone, e.g. an
      // antivirus holding the exe) and the user is told.
      log('$v does not start and there is no previous version to fall back to');
      await _fatal('$e');
      return 1;
    }
    final exitFuture = proc.exitCode.then((c) {
      log('$v exited: ${describeExit(c)}');
      return c;
    });
    if (!trial) return exitFuture;

    int? exit;
    unawaited(exitFuture.then((c) => exit = c));
    // An app older than the started marker never writes it: it just gets
    // the start timeout as a whole.
    var deadline = DateTime.now().add(startTimeout);
    var phase = 'start';
    while (true) {
      if (await _marked(health, v)) break;
      if (phase == 'start' && await _marked(started, v)) {
        phase = 'health';
        deadline = DateTime.now().add(healthTimeout);
        log('$v started, waiting for the first frame');
      }
      if (exit != null) {
        if (exit == exitSecondary) {
          // there was already another instance: the trial did not really
          // start, it does not count as an attempt
          await inst.withState((s) async {
            if (s.pending == v && s.pendingAttempts > 0) {
              s.pendingAttempts--;
              await inst.writeState(s);
            }
          });
          return exitSecondary;
        }
        // Died before confirming: the next _pick retries or rolls back.
        log('$v exited with code ${describeExit(exit!)} before confirming the start');
        return null;
      }
      if (DateTime.now().isAfter(deadline)) {
        // Counts as an attempt (already persisted by _pick): a slow scan of
        // the new exe must not mark it bad at the first try.
        final limit = phase == 'start' ? startTimeout : healthTimeout;
        log(
          'TIMEOUT: $v did not confirm the ${phase == 'start' ? 'start' : 'first frame'} '
          'within ${limit.inSeconds} s: killed, the next round retries or rolls back',
        );
        proc.kill(ProcessSignal.sigkill);
        await exitFuture;
        return null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await _promote(v);
    return exitFuture;
  }

  Future<bool> _marked(String path, String v) async {
    try {
      return (await File(path).readAsString()).trim() == v;
    } on FileSystemException {
      return false;
    }
  }

  Future<void> _promote(String v) async {
    final s = await inst.withState((s) async {
      if (s.pending != v) return s;
      if (s.current != v) s.previous = s.current;
      s.current = v;
      s.pending = null;
      s.pendingAttempts = 0;
      await inst.writeState(s);
      return s;
    });
    log('PROMOTED $v (previous=${s.previous})');
    final removed = await inst.cleanup(s);
    if (removed.isNotEmpty) log('removed: ${removed.join(', ')}');
    if (!layout.selfUpdate) return;
    try {
      await _updateSelf(v);
    } on Object catch (e) {
      log('launcher update failed (will retry): $e');
    }
  }

  /// Updates the launcher with the one included in version [v], if different.
  /// The running file can be RENAMED (even on Windows), not overwritten:
  /// self -> self.old, new -> self. Before swapping them it is checked that
  /// the new one starts (--selftest), because a broken launcher would make
  /// the installation unstartable.
  Future<void> _updateSelf(String v) async {
    final m = await Install.readVersionManifest(inst.versionDir(v));
    final rel = m?['launcher'];
    if (rel is! String) return;
    final src = File(p.joinAll([inst.versionDir(v), ...rel.split('/')]));
    if (!await src.exists()) return;
    final a = sha256.convert(await src.readAsBytes());
    final b = sha256.convert(await File(selfPath).readAsBytes());
    if (a == b) return;
    final tmp = '$selfPath.new';
    await rmrf(tmp);
    await src.copy(tmp);
    chmodPosix(tmp, 493);
    final r = await Process.run(tmp, ['--selftest'], stdoutEncoding: utf8);
    if (r.exitCode != 0 || !(r.stdout as String).contains('protocol=$launcherProtocol')) {
      await rmrf(tmp);
      throw StateError('the new launcher does not pass --selftest');
    }
    var old = '$selfPath.old';
    if (!await rmrf(old)) old = '$selfPath.old-${DateTime.now().millisecondsSinceEpoch}';
    await swapExecutable(selfPath, tmp, old, log: log);
    fsyncDir(p.dirname(selfPath));
    log('launcher updated: ${(r.stdout as String).trim()}');
  }
}

/// Puts [fresh] in place of the running executable [self], which moves to
/// [old] (a running file can be renamed, even on Windows, not overwritten).
/// If the second rename fails the first is undone: otherwise the
/// installation has no launcher at all and every shortcut points to a file
/// that no longer exists.
Future<void> swapExecutable(
  String self,
  String fresh,
  String old, {
  void Function(String)? log,
  Future<void> Function(String from, String to) rename = renameRetry,
}) async {
  await rename(self, old);
  try {
    await rename(fresh, self);
  } on Object catch (e) {
    log?.call('new launcher not moved into place ($e): restoring the old one');
    await rename(old, self);
    await rmrf(fresh);
    rethrow;
  }
}
