// Launcher: the only executable the user starts. Picks the version, starts
// it, watches its first start and rolls back if it does not confirm.
//
// Rules:
//  - if there is a "pending", try it: before starting it, increment and
//    PERSIST pendingAttempts (so a launcher crash or a blackout counts too);
//  - the pending is promoted to current when it writes run/healthy-<v> with
//    its own version number (the app does so after the first frame is drawn);
//  - if it exits before the marker it is retried up to maxTrialAttempts; if
//    it does not write the marker within the timeout (60 s) it is killed: in
//    both cases rollback = it is put in "bad" and current is started;
//  - exit code 75 from the app = "restart me" (it prepared an update);
//  - after a promotion: cleanup (current + previous are kept) and possibly
//    an update of the launcher itself;
//  - if another launcher already supervises the app, this one starts the
//    current version without touching the state: the app finds the active
//    instance, asks it to show itself and exits at once.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'fsutil.dart';
import 'install.dart';
import 'layout.dart';
import 'semver.dart';

const launcherBuild = int.fromEnvironment('LAUNCHER_BUILD', defaultValue: 1);
const launcherProtocol = 1;

/// Line printed by `--selftest`.
String get selftestLine => 'minesync-launcher build=$launcherBuild protocol=$launcherProtocol';

final class Launcher {
  Launcher(this.layout, {required this.healthTimeout, void Function(String)? log})
    : inst = Install(layout.root),
      _log = log;

  final LauncherLayout layout;
  final Install inst;
  final Duration healthTimeout;
  final void Function(String)? _log;
  IOSink? _logFile;

  String get selfPath => layout.selfPath;

  /// Whether there is a stdout to write to: the Windows launcher is a GUI
  /// program (see pe.dart) and, started from a shortcut, has none.
  static final bool _console = () {
    try {
      return !Platform.isWindows || stdioType(stdout) != StdioType.other;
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
    _logFile?.writeln('${DateTime.now().toIso8601String()} $line');
  }

  Future<int> run(List<String> args) async {
    await Directory(inst.root).create(recursive: true);
    _openLogFile();
    try {
      return await _run(args);
    } on Object catch (e, st) {
      // GUI exe on Windows: without this line an error here vanishes entirely
      log('ERROR: $e\n$st');
      return 1;
    } finally {
      await _logFile?.flush();
      await _logFile?.close();
    }
  }

  void _openLogFile() {
    if (_log != null) return;
    final f = File(p.join(inst.root, 'launcher.log'));
    try {
      if (f.existsSync() && f.lengthSync() > 1 << 20) f.renameSync('${f.path}.1');
      _logFile = f.openWrite(mode: FileMode.append);
    } on FileSystemException {
      _logFile = null;
    }
  }

  Future<int> _run(List<String> args) async {
    // A single supervising instance: the lock lasts as long as the process.
    final instLock = await File(p.join(inst.root, 'launcher.lock')).open(mode: FileMode.append);
    try {
      await instLock.lock(FileLock.exclusive);
    } on FileSystemException {
      await instLock.close();
      return _runSecondary(args);
    }
    // Leftovers of a launcher update (on Windows the old exe cannot be
    // deleted while it runs: it is done on the next round).
    await rmrf('$selfPath.old');

    while (true) {
      final pick = await _pick();
      if (pick == null) {
        log('no startable version: installation needs repair');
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

  /// Environment for the app: where the installation is, which version it
  /// is, which command to register for startup with the system (the AppImage
  /// itself, not the launcher mounted inside it). Arguments also go through
  /// the environment: on macOS the Flutter runner does not forward them to
  /// main().
  Map<String, String> _appEnv(String v, List<String> args) => {
    'MINESYNC_ROOT': inst.root,
    'MINESYNC_VERSION': v,
    'MINESYNC_LAUNCHER': Platform.environment['APPIMAGE'] ?? selfPath,
    if (args.contains('--autostart')) 'MINESYNC_AUTOSTART': '1',
  };

  Future<Process> _start(String exe, List<String> args, String v, Map<String, String> env) async {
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
    await Directory(inst.runDir).create(recursive: true);
    await rmrf(health);
    final Process proc;
    try {
      proc = await _start(await inst.entrypoint(v), args, v, {
        ..._appEnv(v, args),
        'MINESYNC_HEALTH_FILE': health,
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
      return moved ? null : 1;
    }
    final exitFuture = proc.exitCode.then((c) {
      log('$v exited: ${describeExit(c)}');
      return c;
    });
    if (!trial) return exitFuture;

    int? exit;
    unawaited(exitFuture.then((c) => exit = c));
    final deadline = DateTime.now().add(healthTimeout);
    while (true) {
      if (await _healthy(health, v)) break;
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
        log('ROLLBACK: $v did not confirm the start within ${healthTimeout.inSeconds} s');
        proc.kill(ProcessSignal.sigkill);
        await exitFuture;
        await inst.withState((s) async {
          _markBad(s, v);
          await inst.writeState(s);
        });
        return null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await _promote(v);
    return exitFuture;
  }

  Future<bool> _healthy(String path, String v) async {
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
    await renameRetry(selfPath, old);
    await renameRetry(tmp, selfPath);
    fsyncDir(p.dirname(selfPath));
    log('launcher updated: ${(r.stdout as String).trim()}');
  }
}
