// Game session in the app: wraps the Session from ms_session (lock, pull,
// server under the guard, automatic saves, final upload) and keeps its
// state for the screens: phase, console, players, saves, serious alerts,
// conflict with local changes and questions to the user (EULA). The engine
// is not duplicated here: the only choice made is how to start the server,
// as in the CLI's `minesync play` command.
import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_log/ms_log.dart';
import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_protocol/shared.dart' show defaultGamePort;
import 'package:ms_session/ms_session.dart';

import 'console_lines.dart';
import 'session_errors.dart';
import 'session_prefs.dart';
import 'session_types.dart';

export 'package:ms_session/ms_session.dart' show SaveRequest, SessionConfig;

export 'console_lines.dart';
export 'session_errors.dart';
export 'session_prefs.dart';
export 'session_types.dart';

/// Starts the server process for an already built command.
typedef ProcessStarter = Future<ServerProcess> Function(LaunchCommand cmd);

/// Looks for the usable Java runtimes for the server folder.
typedef JavaFinder = Future<List<JavaRuntime>> Function(String serverRoot);

/// How the server is started and what is read from the system, replaceable
/// in tests (fake server, fake Java, fixed addresses).
final class SessionEnv {
  const SessionEnv({this.start, this.findJava, this.addresses, this.config, this.pool});

  /// Process start; by default the guard ([guardCommand]).
  final ProcessStarter? start;

  /// Java lookup; by default [findJavaRuntimes].
  final JavaFinder? findJava;

  /// IPv4 addresses of this PC for friends; by default the network
  /// interfaces.
  final Future<List<String>> Function()? addresses;

  /// Session timings (default: the product's).
  final SessionConfig? config;
  final HashPool? pool;
}

/// Guard command: MINESYNC_GUARD, or minesync-guard[.exe] next to the app's
/// executable. Null if it is not found.
List<String>? guardCommand(Map<String, String> env) {
  final fromEnv = env['MINESYNC_GUARD'];
  if (fromEnv != null && fromEnv.isNotEmpty) return [fromEnv];
  final exe = File(Platform.resolvedExecutable);
  final name = Platform.isWindows ? 'minesync-guard.exe' : 'minesync-guard';
  final sibling = File('${exe.parent.path}${Platform.pathSeparator}$name');
  return sibling.existsSync() ? [sibling.path] : null;
}

final _lagRe = RegExp(r"Can't keep up!.*Running (\d+)ms");

/// Game session on a server, for the interface.
final class SessionController extends ChangeNotifier {
  SessionController({
    required this.client,
    required this.space,
    required this.name,
    required this.folder,
    this.env = const SessionEnv(),
    this.processEnv = const {},
    ServerPrefs prefs = const ServerPrefs(),
    this.uploadLimit = 0,
    this.me,
    DateTime Function()? clock,
  }) : _prefs = prefs,
       _autostopOverride = prefs.autostop,
       _now = clock ?? DateTime.now;

  final HubClient client;
  final String space;

  /// Displayed server name.
  final String name;
  final String folder;
  final SessionEnv env;
  final Map<String, String> processEnv;

  /// Name of the host (for the player list).
  final String? me;
  final DateTime Function() _now;
  ServerPrefs _prefs;

  /// Current time (replaceable in tests and previews).
  DateTime now() => _now();

  /// Bandwidth limit for background saves (bytes/s, 0 = none).
  int uploadLimit;

  /// Session parameters: the hub's for this server as soon as the session
  /// has read them, the defaults before that (or the tests' ones).
  SessionConfig get config => _session?.config ?? env.config ?? const SessionConfig();

  Session? _session;
  SyncEngine? _engine;
  StreamSubscription<SessionEvent>? _sub;
  bool _disposed = false;

  SessionPhase _phase = SessionPhase.syncing;
  SessionPhase get phase => _phase;

  /// The session is alive (there is or will be a server on this PC).
  bool get active => switch (_phase) {
    SessionPhase.syncing ||
    SessionPhase.starting ||
    SessionPhase.running ||
    SessionPhase.saving ||
    SessionPhase.stopping ||
    SessionPhase.finalPush => true,
    _ => false,
  };

  /// Error that prevented the session or ended it.
  Object? _error;
  Object? get error => _error;

  SyncException? _conflict;

  /// Diverging local changes ([SessionPhase.conflict] phase).
  SyncException? get conflict => _conflict;

  SessionPrompt? _prompt;
  Completer<bool>? _promptAnswer;

  /// Question awaiting an answer ([answerPrompt]).
  SessionPrompt? get prompt => _prompt;

  DateTime? _startedAt;

  /// When «Play» was pressed.
  DateTime? get startedAt => _startedAt;
  DateTime? _runningSince;
  DateTime? get runningSince => _runningSince;
  DateTime? _endedAt;
  DateTime? get endedAt => _endedAt;

  final _players = <String, DateTime>{};

  /// Online players with their join time.
  Map<String, DateTime> get players => UnmodifiableMapView(_players);
  final _seen = <String>{};

  /// Who joined at least once.
  Set<String> get seenPlayers => Set.unmodifiable(_seen);

  final List<ConsoleEntry> _console = [];

  /// Console lines, oldest first (a growing list).
  List<ConsoleEntry> get console => _console;

  /// Changes with every console line. The session itself does not notify for
  /// them: a server writes many, and only the console shows them.
  ValueListenable<int> get consoleRevision => _consoleRevision;
  final _consoleRevision = ValueNotifier(0);

  /// Changes when lines already in [console] are removed or replaced: whoever
  /// keeps the lines read so far starts again. Otherwise the list only grows.
  int get consoleEpoch => _consoleEpoch;
  int _consoleEpoch = 0;

  void _addLine(ConsoleEntry e) {
    _console.add(e);
    final max = config.consoleLines;
    if (_console.length > max + 200) {
      _console.removeRange(0, _console.length - max);
      _consoleEpoch++;
    }
    if (!_disposed) _consoleRevision.value++;
  }

  final _history = <String>[];

  /// Commands sent, oldest first.
  List<String> get commandHistory => List.unmodifiable(_history);

  SavedInfo? _saved;
  SavedInfo? get lastSaved => _saved;

  UploadInfo? _upload;
  UploadInfo? get upload => _upload;
  DateTime? _uploadStart;

  /// Download of updates from the hub before starting (the
  /// «Update» phase); null when nothing is being downloaded.
  UploadInfo? _download;
  UploadInfo? get download => _download;
  DateTime? _downloadStart;
  int? _measured;

  /// Upload speed measured without a limit (bytes/s).
  int? get measuredUploadBps => _measured;

  LaunchInfo? _launch;
  LaunchInfo? get launchInfo => _launch;

  List<String> _addresses = const [];

  /// IPv4 addresses of this PC.
  List<String> get addresses => _addresses;

  int _crashes = 0;

  final _alerts = <String>{};

  /// Serious alerts: `lockLost`, `spaceGone`, `hubDiskFull`.
  Set<String> get alerts => Set.unmodifiable(_alerts);
  DateTime? _alertAt;
  DateTime? get alertAt => _alertAt;

  bool _hubLost = false;

  /// The hub does not answer uploads: the game goes on locally.
  bool get hubUnreachable => _hubLost;

  int? _lagMs;
  DateTime? _lagAt;

  /// After startup, how long server lag is not reported.
  static const lagGrace = Duration(minutes: 2);

  /// Server lag if reported in the last 2 minutes.
  int? get lagMs =>
      _lagAt != null && _now().difference(_lagAt!) < const Duration(minutes: 2) ? _lagMs : null;

  final _notices = <SessionNoticeEntry>[];

  /// Recent notices, newest first.
  List<SessionNoticeEntry> get notices => _notices.reversed.toList();

  /// The final upload failed: the last save is only on this PC (it will be
  /// uploaded in the next session).
  bool get finalUploadFailed => _notices.any((n) => n.code == 'finalPushFailed');

  /// The session gave the server back: it is free for the others.
  bool get lockReleased => _session?.lockReleased ?? false;

  final _signals = StreamController<SessionSignal>.broadcast();

  /// Events to report to the user.
  Stream<SessionSignal> get signals => _signals.stream;

  Completer<void> _done = Completer<void>();

  /// Completes when the session is over (even with an error or conflict).
  Future<void> get done => _done.future;

  /// Local choice about automatic shutdown (the server's preference on this
  /// PC, or the session's switch); null = the hub's.
  bool? _autostopOverride;

  /// Automatic shutdown in use: the local choice if there is one, otherwise
  /// the hub's for this server.
  bool get autostop => _autostopOverride ?? config.autostop;

  /// Changes automatic shutdown for this session only.
  set autostop(bool v) {
    _autostopOverride = v;
    _session?.autostop = v;
    _notify();
  }

  /// Time of the next automatic save, if a game is running.
  DateTime? get nextSaveAt {
    final since = _runningSince;
    if (since == null || !(phase == SessionPhase.running || phase == SessionPhase.saving)) {
      return null;
    }
    final planned = _session?.nextAutosave;
    if (planned != null) return planned;
    final every = config.autosaveEvery;
    final elapsed = _now().difference(since);
    final k = elapsed.inMicroseconds ~/ every.inMicroseconds + 1;
    return since.add(every * k);
  }

  // --- start -----------------------------------------------------------------

  /// Starts the session. With [force] it takes the lock even if someone else
  /// holds it (double confirmation in the interface): only if the holder is
  /// still [expect], the one shown in the confirmation.
  Future<void> start({bool force = false, LockHolder? expect}) async {
    _startedAt ??= _now();
    if (force) {
      // the lock is released without taking it: taking it for a game and
      // releasing it would leave a 0 s game in the History
      try {
        await client.forceReleaseLock(space, expect: expect);
      } on Object catch (e) {
        _fail(e);
        return;
      }
    }
    unawaited(_loadAddresses());
    await _attempt(discardLocal: false);
  }

  Future<void> _loadAddresses() async {
    try {
      final f = env.addresses ?? _localAddresses;
      _addresses = await f();
      _session?.address = _addresses.firstOrNull;
      _notify();
    } on Object {
      // without addresses only the port is shown
    }
  }

  static Future<List<String>> _localAddresses() async {
    final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4);
    return [
      for (final i in ifs)
        for (final a in i.addresses)
          if (!a.isLoopback && !a.isLinkLocal) a.address,
    ];
  }

  LockInfo _lockInfo(String action) =>
      LockInfo(client: 'minesync/$minesyncVersion', action: action, players: const []);

  SyncEngine _makeEngine() =>
      SyncEngine(client, space, folder, pool: env.pool, onProgress: _onProgress)
        ..uploadLimit = uploadLimit;

  Future<void> _attempt({required bool discardLocal}) async {
    _setPhase(SessionPhase.syncing);
    _error = null;
    _conflict = null;
    if (_done.isCompleted) _done = Completer<void>();
    // a server of an earlier session still alive in this folder (the app
    // died and its guard is still stopping it, or on POSIX the guard died
    // too and left it orphaned) would write the same world as the new one,
    // and the sync would run under it: it is settled first, before the lock
    try {
      if (await settleEarlierServer(guardPidFile(folder)) == EarlierServer.running) {
        throw const ServerStillRunning();
      }
    } on Object catch (e) {
      _fail(e);
      _notify();
      return;
    }
    final engine = _engine = _makeEngine();
    final s = _session = Session(
      engine: engine,
      launch: _launchServer,
      parse: minecraftParse,
      config: config,
      // automatic saves, shutdown and restarts as the hub wants them
      followHub: true,
      address: _addresses.firstOrNull,
    )..autostopOverride = _autostopOverride;
    await _sub?.cancel();
    _sub = s.events.listen(_onEvent);
    try {
      await s.run(discardLocal: discardLocal);
      _endedAt = _now();
      _setPhase(s.state == SessionState.ended ? SessionPhase.ended : SessionPhase.failed);
      _signal(SignalEnded(ok: s.state == SessionState.ended));
    } on SyncException catch (e) {
      if (e.kind == SyncErrorKind.dirtyLocal) {
        _conflict = e;
        _setPhase(SessionPhase.conflict);
      } else {
        _fail(e);
      }
    } on Object catch (e) {
      _fail(e);
    }
    if (_phase != SessionPhase.conflict && !_done.isCompleted) _done.complete();
    _notify();
  }

  void _fail(Object e) {
    _error = e;
    _endedAt = _now();
    _setPhase(SessionPhase.failed);
    _signal(const SignalEnded(ok: false));
    if (!_done.isCompleted) _done.complete();
  }

  /// Server start as in `minesync play`: detection, EULA (asked of the
  /// user), port, Java, command and guard.
  Future<ServerProcess> _launchServer() async {
    final layout = detectServer(folder);
    if (layout.launch == null) throw const NoLaunchFound();
    if (!isEulaAccepted(layout.workDir)) {
      if (!await _ask(SessionPrompt.eula)) throw const EulaDeclined();
      await acceptEula(layout.workDir);
    }
    final props = readServerProperties(layout.workDir);
    final port = serverPort(props) ?? defaultGamePort;
    _session?.port = port;
    JavaRuntime? java;
    final manual = _prefs.javaPath;
    if (manual != null) {
      java = await probeJava(manual);
    } else {
      final find = env.findJava ?? ((root) => findJavaRuntimes(serverRoot: root, env: processEnv));
      java = pickJava(await find(layout.workDir), layout.requiredJavaMajor);
    }
    final needsJava = layout.launch is! ScriptLaunch;
    if (needsJava && java == null) throw JavaMissing(layout.requiredJavaMajor);
    final cmd = buildLaunch(layout, java: java, xmxMiB: _prefs.xmxMiB, baseEnv: processEnv);
    _launch = LaunchInfo(
      label: layout.label,
      javaVersion: java?.version,
      xmxMiB: _prefs.xmxMiB,
      port: port,
      maxPlayers: int.tryParse(props['max-players'] ?? ''),
    );
    _addNote(ConsoleNote.starting, [layout.label, java?.version, _prefs.xmxMiB]);
    final start = env.start ?? _guardStart;
    return start(cmd);
  }

  Future<ServerProcess> _guardStart(LaunchCommand cmd) async {
    final guard = guardCommand(processEnv);
    if (guard == null) throw const GuardMissing();
    return GuardServerProcess.start(
      guard,
      cmd,
      pidFile: guardPidFile(folder),
      logPath: joinPath(logDir(processEnv), 'guard.log'),
    );
  }

  Future<bool> _ask(SessionPrompt p) {
    final c = _promptAnswer = Completer<bool>();
    _prompt = p;
    _notify();
    return c.future;
  }

  /// Answers the pending question ([prompt]).
  void answerPrompt(bool yes) {
    final c = _promptAnswer;
    _prompt = null;
    _promptAnswer = null;
    if (c != null && !c.isCompleted) c.complete(yes);
    _notify();
  }

  /// Choice when facing diverging local changes.
  Future<void> resolveConflict(ConflictChoice choice) async {
    if (_phase != SessionPhase.conflict) return;
    switch (choice) {
      case ConflictChoice.cancel:
        _conflict = null;
        _endedAt = _now();
        _setPhase(SessionPhase.cancelled);
        if (!_done.isCompleted) _done.complete();
        _notify();
      case ConflictChoice.useHub:
        await _attempt(discardLocal: true);
      case ConflictChoice.keepMine:
        _setPhase(SessionPhase.syncing);
        try {
          await _keepMine();
        } on Object catch (e) {
          _fail(e);
          _notify();
          return;
        }
        await _attempt(discardLocal: false);
    }
  }

  /// The local changes become a new version on top of the hub's head (the
  /// files stay this PC's). The previous head stays in the history. The
  /// local base moves to the head only with the commit ([SyncEngine.push]'s
  /// `onTopOf`): before, it was rewritten first, and a failed upload left a
  /// base the files never had, so the conflict was not asked again and the
  /// next session uploaded the folder as plain local changes over a head it
  /// had not seen.
  Future<void> _keepMine() async {
    final lock = await client.acquireLock(space, _lockInfo('push'));
    try {
      final engine = _makeEngine();
      final head = (await client.space(space)).summary.head;
      await engine.clearOutbox();
      final Base onTop;
      if (head == null) {
        onTop = Base(space, 0, emptyDigest, Manifest.empty);
      } else {
        final g = await client.generation(space, n: head.n);
        onTop = Base(space, g.n, g.digest, g.manifest);
      }
      await engine.push(
        lock: lock,
        message: 'local changes kept over #${head?.n ?? 0}',
        onTopOf: onTop,
      );
      _notices.add(SessionNoticeEntry(_now(), 'keptMine'));
    } finally {
      try {
        await client.releaseLock(space, lock.token);
      } on Object {
        // it expires by itself
      }
    }
  }

  // --- commands --------------------------------------------------------------

  /// Save requested by the user.
  SaveRequest saveNow() => _session?.saveNow() ?? SaveRequest.notRunning;

  /// Clean stop (saves, uploads, frees the server).
  Future<void> stop() async {
    _addNote(ConsoleNote.stopping, const []);
    await _session?.stop();
  }

  /// Clean stop and wait for the end, at most [max]. True if the session
  /// finished in time.
  Future<bool> stopAndWait({Duration max = const Duration(seconds: 60)}) async {
    if (!active) return true;
    unawaited(stop());
    try {
      await done.timeout(max);
      return true;
    } on TimeoutException {
      return false;
    }
  }

  /// Command for the server; `stop` is the clean stop.
  Future<void> send(String command) async {
    final c = command.trim();
    if (c.isEmpty) return;
    if (_history.isEmpty || _history.last != c) _history.add(c);
    if (c != 'stop') {
      _addLine(ConsoleEntry(at: _now(), kind: ConsoleKind.cmd, level: 'CMD', text: '> $c'));
    }
    await _session?.send(c);
  }

  /// Server preferences changed during the session (they apply from the
  /// next start, except automatic shutdown).
  void updatePrefs(ServerPrefs p) {
    _prefs = p;
    final a = p.autostop;
    if (a != null) autostop = a;
  }

  /// New bandwidth limit (applies from the next upload).
  void setUploadLimit(int bytesPerSecond) {
    uploadLimit = bytesPerSecond;
    _engine?.uploadLimit = bytesPerSecond;
  }

  // --- events ----------------------------------------------------------------

  void _onEvent(SessionEvent e) {
    switch (e) {
      case StateChanged(:final state):
        _onState(state);
      case LineReceived(:final line):
        _addLine(classifyLine(line));
        final lag = _lagRe.firstMatch(line.text);
        // in the first minutes a server with many mods loads the world and
        // falls behind: that is normal, not a problem to report
        final since = _runningSince;
        final settled =
            since != null && phase == SessionPhase.running && _now().difference(since) >= lagGrace;
        // a line only concerns the console, unless it says the server lags
        if (lag == null || !settled) return;
        _lagMs = int.parse(lag[1]!);
        _lagAt = _now();
      case PlayersChanged(:final players):
        final now = _now();
        _players.removeWhere((k, _) => !players.contains(k));
        for (final p in players) {
          _players.putIfAbsent(p, () => now);
          _seen.add(p);
        }
        _session?.address ??= _addresses.firstOrNull;
      case SavedToHub(:final generation, :final at):
        _saved = SavedInfo(generation, at);
        _upload = null;
        _addNote(ConsoleNote.uploaded, [generation]);
        if (_hubLost) {
          _hubLost = false;
          _signal(const SignalHubBack());
        }
        _signal(const SignalSaved());
      case SessionWarning(:final code, :final cause, :final paths):
        _notices.add(SessionNoticeEntry(_now(), code, paths: paths));
        while (_notices.length > 20) {
          _notices.removeAt(0);
        }
        if (code == 'uploadFailed' || code == 'finalPushFailed') _upload = null;
        if (cause is HubUnreachable || cause is TransferStalled) {
          if (!_hubLost) {
            _hubLost = true;
            _signal(const SignalHubLost());
          }
        }
      case SessionAlert(:final kind):
        if (_alerts.add(kind)) {
          _alertAt = _now();
          _signal(SignalAlert(kind));
        }
      case ServerCrashed(:final exitCode, :final restarting):
        _crashes++;
        final errs = crashLines(_console);
        final crash = CrashInfo(
          at: _now(),
          restarting: restarting,
          attempt: _crashes,
          maxAttempts: config.maxRestarts,
          lastErrors: errs,
          savedN: _saved?.n,
        );
        _addNote(ConsoleNote.crashed, [exitCode]);
        _signal(SignalCrashed(crash));
      case TransferProgress() || SettingsApplied():
        break;
    }
    _notify();
  }

  void _onState(SessionState s) {
    switch (s) {
      case SessionState.syncing || SessionState.idle:
        _setPhase(SessionPhase.syncing);
      case SessionState.starting:
        // only the first start follows an update, not a restart
        if (_phase == SessionPhase.syncing) {
          if (_session?.backup case final dir?) {
            _notices.add(SessionNoticeEntry(_now(), 'localBackup', paths: [dir]));
          }
        }
        _setPhase(SessionPhase.starting);
      case SessionState.running:
        if (_phase == SessionPhase.starting) {
          _runningSince = _now();
          _addNote(ConsoleNote.ready, const []);
        } else if (_phase == SessionPhase.saving) {
          _addNote(ConsoleNote.autosaved, const []);
        }
        _setPhase(SessionPhase.running);
      case SessionState.saving:
        _setPhase(SessionPhase.saving);
      case SessionState.stopping:
        _setPhase(SessionPhase.stopping);
      case SessionState.finalPush:
        _setPhase(SessionPhase.finalPush);
      case SessionState.ended || SessionState.failed:
        // the final phase is decided when run() returns
        break;
    }
  }

  void _onProgress(SyncProgress p) {
    if (p.phase == 'download' && p.total > 0) {
      final now = _now();
      _downloadStart ??= now;
      final secs = now.difference(_downloadStart!).inMilliseconds / 1000;
      _download = UploadInfo(
        done: p.done,
        total: p.total,
        bytesPerSecond: secs <= 0 ? 0 : (p.done / secs).round(),
        files: p.files,
        totalFiles: p.totalFiles,
      );
      _notify();
    } else if (p.phase == 'upload' && p.total > 0) {
      final now = _now();
      _uploadStart ??= now;
      final secs = now.difference(_uploadStart!).inMilliseconds / 1000;
      final bps = secs <= 0 ? 0 : (p.done / secs).round();
      _upload = UploadInfo(done: p.done, total: p.total, bytesPerSecond: bps);
      // the measurement is useful only without a limit and on a non-tiny upload
      if (uploadLimit == 0 && p.done >= 1 << 20 && secs >= 1) _measured = bps;
      _notify();
    } else if (p.phase == 'commit' || p.phase == 'scan') {
      _uploadStart = null;
      if (p.phase == 'commit') _upload = null;
      _notify();
    }
  }

  void _addNote(ConsoleNote n, List<Object?> args) {
    final kind = switch (n) {
      ConsoleNote.starting || ConsoleNote.stopping => ConsoleKind.dim,
      ConsoleNote.crashed => ConsoleKind.err,
      _ => ConsoleKind.ok,
    };
    _addLine(ConsoleEntry(at: _now(), kind: kind, level: 'MS', note: n, args: args));
    _notify();
  }

  void _setPhase(SessionPhase p) {
    if (_phase == p) return;
    _phase = p;
    // the update download only applies to the «Update» phase
    if (p != SessionPhase.syncing) {
      _download = null;
      _downloadStart = null;
    }
    _notify();
  }

  void _signal(SessionSignal s) {
    if (!_signals.isClosed) _signals.add(s);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// For tests: a progress update as the sync engine sends it.
  @visibleForTesting
  void debugProgress(SyncProgress p) => _onProgress(p);

  /// For previews and screen tests: sets the state by hand.
  @visibleForTesting
  void debugSet({
    SessionPhase? phase,
    DateTime? startedAt,
    DateTime? runningSince,
    Map<String, DateTime>? players,
    List<ConsoleEntry>? console,
    SavedInfo? saved,
    UploadInfo? upload,
    UploadInfo? download,
    LaunchInfo? launch,
    List<String>? addresses,
    Set<String>? alerts,
    DateTime? alertAt,
    bool? hubUnreachable,
    int? lagMs,
    List<SessionNoticeEntry>? notices,
    Object? error,
    SyncException? conflict,
    SessionPrompt? prompt,
  }) {
    if (phase != null) {
      _phase = phase;
      if (phase != SessionPhase.syncing) _download = null;
      if (!active && !_done.isCompleted) _done.complete();
    }
    if (startedAt != null) _startedAt = startedAt;
    if (runningSince != null) _runningSince = runningSince;
    if (players != null) {
      _players
        ..clear()
        ..addAll(players);
      _seen.addAll(players.keys);
    }
    if (console != null) {
      _console
        ..clear()
        ..addAll(console);
      _consoleEpoch++;
      _consoleRevision.value++;
    }
    if (saved != null) _saved = saved;
    _upload = upload ?? _upload;
    _download = download ?? _download;
    if (launch != null) _launch = launch;
    if (addresses != null) _addresses = addresses;
    if (alerts != null) _alerts.addAll(alerts);
    if (alertAt != null) _alertAt = alertAt;
    if (hubUnreachable != null) _hubLost = hubUnreachable;
    if (lagMs != null) {
      _lagMs = lagMs;
      _lagAt = _now();
    }
    if (notices != null) _notices.addAll(notices.reversed);
    if (error != null) _error = error;
    if (conflict != null) _conflict = conflict;
    if (prompt != null) _prompt = prompt;
    _notify();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _sub?.cancel();
    _signals.close();
    _consoleRevision.dispose();
    final c = _promptAnswer;
    if (c != null && !c.isCompleted) c.complete(false);
    super.dispose();
  }
}
