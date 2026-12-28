// Game session: the host takes the lock, brings the local copy to the hub
// head, starts the server, saves periodically to the hub without stopping
// the game and at the end uploads the state and releases the lock.
//
// Automatic save: save-off → save-all flush → server confirmation → wait for
// the files to settle → snapshot into the outbox → save-on, right away; the
// upload to the hub happens afterwards, in the background, and never
// overlaps the next cycle.
import 'dart:async';
import 'dart:collection';

import 'package:logging/logging.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';

import 'server_process.dart';

final _log = Logger('session');

/// Session state.
enum SessionState {
  idle,

  /// Lock, upload of pending changes, pull.
  syncing,

  /// Server started, waiting for "Done".
  starting,
  running,

  /// Save cycle (server in save-off).
  saving,
  stopping,

  /// Final upload to the hub.
  finalPush,
  ended,
  failed,
}

/// Events for the interfaces.
sealed class SessionEvent {
  const SessionEvent();
}

final class StateChanged extends SessionEvent {
  const StateChanged(this.state);
  final SessionState state;
}

final class LineReceived extends SessionEvent {
  const LineReceived(this.line);
  final ServerLine line;
}

final class PlayersChanged extends SessionEvent {
  const PlayersChanged(this.players);
  final Set<String> players;
}

/// State saved on the hub: generation and time of the snapshot.
final class SavedToHub extends SessionEvent {
  const SavedToHub(this.generation, this.at);
  final int generation;
  final DateTime at;
}

/// Problem that does not stop the session (save skipped, hub unreachable,
/// unreadable files...). [code] is stable, [cause] is for the logs.
final class SessionWarning extends SessionEvent {
  const SessionWarning(this.code, {this.cause, this.paths = const []});
  final String code;
  final Object? cause;
  final List<String> paths;
}

/// Serious, persistent problem to show for as long as the session lasts.
final class SessionAlert extends SessionEvent {
  const SessionAlert(this.kind);

  /// `lockLost`, `spaceGone`, `hubDiskFull`.
  final String kind;
}

final class ServerCrashed extends SessionEvent {
  const ServerCrashed(this.exitCode, {required this.restarting});
  final int? exitCode;
  final bool restarting;
}

final class TransferProgress extends SessionEvent {
  const TransferProgress(this.progress);
  final SyncProgress progress;
}

/// Outcome of a manual save request.
enum SaveRequest { started, queued, notRunning }

/// The hub's `sessions` settings changed (read at start and at every
/// automatic save, with [Session.followHub]).
final class SettingsApplied extends SessionEvent {
  const SettingsApplied(this.config);
  final SessionConfig config;
}

/// Session parameters. The defaults are the hub's factory ones
/// («Admin › Game sessions», [SessionSettings]); with [Session.followHub] the
/// session uses the effective ones of the space.
final class SessionConfig {
  const SessionConfig({
    this.autosaveEvery = const Duration(minutes: 5),
    this.emptyStopAfter = const Duration(minutes: 30),
    this.autostop = true,
    this.maxRestarts = 2,
    this.flushWait = const Duration(seconds: 60),
    this.quietStable = const Duration(seconds: 1),
    this.quietCap = const Duration(seconds: 15),
    this.consoleLines = 2000,
    this.uploadRetry = const Duration(seconds: 15),
    this.saveOnRetry = const [Duration(seconds: 1), Duration(seconds: 3), Duration(seconds: 10)],
  });

  final Duration autosaveEvery;

  /// Shutdown after this long without players; null = never.
  final Duration? emptyStopAfter;

  /// Automatic shutdown on by default (the session can change it on the fly,
  /// see [Session.autostop]).
  final bool autostop;

  /// Automatic restarts after a crash.
  final int maxRestarts;

  /// This configuration with the hub's `sessions` values (automatic save,
  /// shutdown, restarts); the rest stays as it is.
  SessionConfig withHub(SessionSettings s) => SessionConfig(
    autosaveEvery: Duration(minutes: s.autosaveMinutes),
    emptyStopAfter: Duration(minutes: s.autostopMinutes),
    autostop: s.autostop,
    maxRestarts: s.crashRestarts,
    flushWait: flushWait,
    quietStable: quietStable,
    quietCap: quietCap,
    consoleLines: consoleLines,
    uploadRetry: uploadRetry,
    saveOnRetry: saveOnRetry,
  );

  /// The same values that matter to the player.
  bool sameAs(SessionConfig o) =>
      autosaveEvery == o.autosaveEvery &&
      emptyStopAfter == o.emptyStopAfter &&
      autostop == o.autostop &&
      maxRestarts == o.maxRestarts;

  /// Wait for the save confirmation, re-armed at every server line.
  final Duration flushWait;

  /// The files must stay still this long before the snapshot.
  final Duration quietStable;
  final Duration quietCap;

  /// Console lines kept in memory for whoever opens the view later.
  final int consoleLines;

  /// After an upload that failed because the hub does not answer, how often
  /// to retry the pending snapshot (without waiting for the next save).
  final Duration uploadRetry;

  /// Waits before each new try of a `save-on` that failed (a console busy
  /// for a moment): until it goes through, the server writes nothing to
  /// disk, and only the next autosave would send another one.
  final List<Duration> saveOnRetry;
}

/// Game session on a space.
final class Session {
  Session({
    required this.engine,
    required this.launch,
    required this.parse,
    this.config = const SessionConfig(),
    this.followHub = false,
    this.address,
    this.port,
  });

  final SyncEngine engine;
  final ServerLauncher launch;
  final LineParser parse;

  /// Parameters in use. With [followHub] they change when the hub says so.
  SessionConfig config;

  /// Uses the space's effective `sessions` settings (`GET /spaces/{id}`),
  /// read at start and after every automatic save.
  final bool followHub;
  String? address;

  /// Server port for the players (known after the pull, from
  /// server.properties).
  int? port;

  HubClient get _client => engine.client;
  String get _space => engine.space;

  final _events = StreamController<SessionEvent>.broadcast();
  Stream<SessionEvent> get events => _events.stream;

  SessionState _state = SessionState.idle;
  SessionState get state => _state;

  final Set<String> _players = SplayTreeSet<String>();
  Set<String> get players => Set.unmodifiable(_players);

  /// Last console lines.
  final console = ListQueue<ServerLine>();

  /// Local choice about automatic shutdown for this session; null = the one
  /// of [config] (that is, the hub's with [followHub]).
  bool? autostopOverride;

  /// Automatic shutdown when the server is empty (changeable on the fly:
  /// assigning it counts as a local choice and wins over the hub).
  bool get autostop => autostopOverride ?? config.autostop;
  set autostop(bool v) {
    final was = autostop;
    autostopOverride = v;
    _autostopChanged(was);
  }

  DateTime? _nextAutosave;

  /// When the next automatic save fires (null if the server is not in
  /// play).
  DateTime? get nextAutosave => _nextAutosave;

  LockGrant? _lock;
  final _lockCt = CancelToken();
  LockKeeper? _keeper;
  Exclusions _ex = Exclusions(const []);
  ServerProcess? _proc;
  bool _stopRequested = false;
  bool _serverStopping = false;
  String? _lockProblem;
  int _restarts = 0;
  Timer? _autosaveTimer;
  Timer? _emptyTimer;

  /// Since when the running server has been empty (null if someone is there
  /// or the server is not in play).
  DateTime? _emptySince;

  /// Retry of the pending snapshot upload (hub unreachable).
  Timer? _retryTimer;

  bool _saving = false;
  bool _manualQueued = false;

  /// Save cycle in progress (save-all, snapshot): the final upload and the one
  /// after a crash wait for it, so two pushes on the same base never start.
  Future<void>? _cycle;

  /// The final upload has begun: no new cycle or upload.
  bool _finalizing = false;

  /// The final upload failed: the real world is only on this PC and the lock
  /// is not released (see [run]).
  bool _finalPushFailed = false;

  /// The upload after the last crash failed: the newest world is only on this
  /// PC until another upload goes through.
  bool _crashLeft = false;
  Completer<void>? _upload;
  CancelToken? _uploadCt;
  Completer<bool>? _flush;
  DateTime _lastLine = DateTime.now();

  void _emit(SessionEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  void _setState(SessionState s) {
    if (_state == s) return;
    final wasReady = _state == SessionState.running || _state == SessionState.saving;
    _state = s;
    _emit(StateChanged(s));
    // ready or no longer ready: the hub knows at once (port probe)
    final ready = s == SessionState.running || s == SessionState.saving;
    if (ready != wasReady) _keeper?.beatNow();
  }

  LockInfo _info() => LockInfo(
    client: 'minesync/$minesyncVersion',
    action: 'play',
    players: _players.toList(),
    port: port,
    address: address,
    // the port is probed only with the server listening (not while it starts
    // or restarts after a crash)
    ready: _state == SessionState.running || _state == SessionState.saving,
    saves: _saves,
  );

  /// Successful automatic saves (even with nothing to upload): it goes into
  /// the lock, so the hub knows the session saves even when the world is
  /// still and no new generations appear.
  int _saves = 0;

  /// Runs the whole session. Returns when it is over; throws if it could not
  /// start (someone else's lock, diverging local changes...).
  Future<void> run({bool discardLocal = false}) async {
    _setState(SessionState.syncing);
    // diverging local changes: discovered before taking the lock, which
    // would otherwise be taken and released (a phantom game for the hub).
    // It also holds with a pending snapshot: if the hub has moved on, the
    // local files containing it diverge in the same way.
    if (!discardLocal) {
      try {
        await engine.checkPull();
      } on SyncException catch (e) {
        if (e.kind == SyncErrorKind.dirtyLocal && e.diverged) {
          _setState(SessionState.failed);
          rethrow;
        }
      } on Object {
        // hub unreachable or something else: the normal pass will say so
      }
    }
    try {
      _lock = await _client.acquireLock(_space, _info());
    } on Object {
      _setState(SessionState.failed);
      rethrow;
    }
    _keeper = LockKeeper(_client, _space, _lock!, cancel: _lockCt, info: _info)..start();
    _lockCt.onCancel(() => _onLockProblem(_lockCt.reason));
    var failed = false;
    try {
      await _preSync(discardLocal);
      await _runServer();
      if (_lockProblem == null) await _finalPush();
    } on Object {
      failed = true;
      rethrow;
    } finally {
      _stopAutosave();
      _emptyTimer?.cancel();
      _keeper?.stop();
      // with the final upload failed the lock stays: it expires by itself and
      // the others see the game as "not responding" instead of a free but
      // old world. This PC's next session uploads the leftover files.
      if (_lockProblem == null && !_finalPushFailed) {
        try {
          await _client.releaseLock(_space, _lock!.token);
          _lockReleased = true;
        } on Object catch (e) {
          // hub unreachable right at the end: retry until the lock would
          // expire, so the others do not see a phantom game and then "not
          // responding" after a normal shutdown
          if (_hubDown(e)) {
            _log.warning('lock of $_space not released: trying again until it expires', e);
            _release = _releaseLater(_lock!);
          } else {
            _lockLeft(e);
          }
        }
      }
      _setState(failed || _crashedOut ? SessionState.failed : SessionState.ended);
      await _events.close();
    }
  }

  bool _crashedOut = false;

  /// Folder with the local files that the pull at the start replaced with the
  /// hub's, if there were any; known from [SessionState.starting].
  String? get backup => _backup;
  String? _backup;

  /// The hub has the lock back: the server is free for the others.
  bool get lockReleased => _lockReleased;
  bool _lockReleased = false;

  /// The lock still being released after the end of the session, with the hub
  /// unreachable: a program that is about to exit waits for it.
  Future<void> get released => _release;
  Future<void> _release = Future.value();

  /// Runs after the end of the session: only the log can say how it went.
  Future<void> _releaseLater(LockGrant lock) async {
    final until = DateTime.now().add(Duration(milliseconds: lock.ttlMs));
    while (DateTime.now().isBefore(until)) {
      await Future<void>.delayed(config.uploadRetry);
      try {
        await _client.releaseLock(_space, lock.token);
        _lockReleased = true;
        _log.info('lock of $_space released');
        return;
      } on Object catch (e) {
        if (_hubDown(e)) continue;
        _lockLeft(e);
        return;
      }
    }
    _log.warning('lock of $_space never released: it has expired by now');
  }

  /// The hub answered that it does not release the lock.
  void _lockLeft(Object e) {
    if (e is ApiError && (e.code == ErrorCode.lockLost || e.code == ErrorCode.spaceGone)) {
      _log.info('lock of $_space already gone', e);
    } else {
      _log.warning('lock of $_space not released: it expires by itself', e);
    }
  }

  /// Before the game: leftover snapshot, non-diverging local changes
  /// (uploaded), then pull of the head.
  Future<void> _preSync(bool discardLocal) async {
    final d = await _client.space(_space);
    _ex = Exclusions(d.exclusions);
    _applyHub(d);
    try {
      await engine.pushSnapshot(lock: _lock!, keepAlive: false);
    } on SyncException catch (e) {
      if (e.kind != SyncErrorKind.staleBase && e.kind != SyncErrorKind.snapshotStale) rethrow;
    }
    try {
      _backup = (await engine.pull(discardLocal: discardLocal)).backup;
    } on SyncException catch (e) {
      if (e.kind != SyncErrorKind.dirtyLocal || e.diverged) rethrow;
      // the last upload had not arrived: do it now
      await engine.push(lock: _lock!, keepAlive: false, message: AutoMessage.recovered);
      await engine.pull();
    }
  }

  Future<void> _runServer() async {
    while (true) {
      // a stop (or a lost lock) that arrived without a live server, before
      // the first start or during the push after a crash, counts the same
      if (_stopRequested || _lockProblem != null) return;
      _setState(SessionState.starting);
      _serverStopping = false;
      final ServerProcess proc;
      try {
        proc = _proc = await launch();
      } on Object {
        // no restart: without this the lock would be released with the world
        // of the crash only on this PC, and the others would start from the
        // old one
        if (_crashLeft && _lockProblem == null) await _finalPush();
        rethrow;
      }
      // stop arrived while the server was starting: stop() did not see it yet
      if (_stopRequested || _lockProblem != null) unawaited(proc.stop());
      final done = Completer<void>();
      final sub = proc.lines.listen(_onLine, onDone: done.complete);
      final end = await proc.exit;
      await done.future.timeout(const Duration(seconds: 5), onTimeout: () {});
      await sub.cancel();
      _stopAutosave();
      _emptyTimer?.cancel();
      _emptySince = null;
      _abortFlush();
      if (_players.isNotEmpty) {
        _players.clear();
        _emit(PlayersChanged(players));
      }
      if (_stopRequested || _lockProblem != null) return;
      // /stop given by an operator in game: intended shutdown, not a crash
      if (_serverStopping && end.exitCode == 0) return;

      // crash: the current state is made safe, then restart if possible
      final restarting = _restarts < config.maxRestarts;
      _emit(ServerCrashed(end.exitCode, restarting: restarting));
      await _endCycle();
      try {
        await engine.clearOutbox();
        await engine.push(lock: _lock!, keepAlive: false, message: AutoMessage.afterCrash);
        _crashLeft = false;
      } on Object catch (e) {
        _crashLeft = true;
        _emit(SessionWarning('pushAfterCrashFailed', cause: e));
      }
      if (!restarting || _lockProblem != null) {
        _crashedOut = true;
        return;
      }
      _restarts++;
    }
  }

  void _onLine(ServerLine l) {
    _lastLine = l.at;
    console.add(l);
    while (console.length > config.consoleLines) {
      console.removeFirst();
    }
    _emit(LineReceived(l));
    final f = parse(l.text);
    switch (f) {
      case FactStarted():
        _setState(SessionState.running);
        _armAutosave();
        _emptySince = _players.isEmpty ? DateTime.now() : null;
        _armEmpty();
      case FactJoined(:final name):
        if (_players.add(name)) _emit(PlayersChanged(players));
        _emptySince = null;
        _armEmpty();
      case FactLeft(:final name):
        if (_players.remove(name)) _emit(PlayersChanged(players));
        if (_players.isEmpty) _emptySince = DateTime.now();
        _armEmpty();
      case FactSaved():
        final c = _flush;
        if (c != null && !c.isCompleted) c.complete(true);
      case FactStopping():
        final first = !_serverStopping;
        _serverStopping = true;
        _setState(SessionState.stopping);
        // /stop given in game: the shutdown still goes through the process, so
        // the guard supervises the grace and closes the console (a script with
        // `pause` at the end, like Forge's run.bat, would otherwise not exit)
        final p = _proc;
        if (first && !_stopRequested && p != null && p.running) unawaited(p.stop());
      case null:
        break;
    }
  }

  /// Shutdown when the server has been empty for `config.emptyStopAfter`. It
  /// is re-armed when players, the shutdown choice or the hub settings
  /// change, and at the end of every save: if the time runs out during a
  /// save, the server stops as soon as it finishes.
  void _armEmpty() {
    _emptyTimer?.cancel();
    _emptyTimer = null;
    final after = config.emptyStopAfter;
    final since = _emptySince;
    if (after == null || since == null || _players.isNotEmpty || !autostop) return;
    final left = since.add(after).difference(DateTime.now());
    _emptyTimer = Timer(left.isNegative ? Duration.zero : left, () {
      _emptyTimer = null;
      if (autostop && _players.isEmpty && _state == SessionState.running && !_stopRequested) {
        _emit(const SessionWarning('autostop'));
        unawaited(stop());
      }
    });
  }

  /// Automatic shutdown switched back on counts from now: the server does
  /// not stop abruptly just because it had been empty for a while.
  void _autostopChanged(bool was) {
    if (!was && autostop && _emptySince != null) _emptySince = DateTime.now();
    _armEmpty();
  }

  void _stopAutosave() {
    _autosaveTimer?.cancel();
    _autosaveTimer = null;
    _nextAutosave = null;
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  /// The hub did not answer during a save: every [SessionConfig.uploadRetry]
  /// it is probed with a light request and, as soon as it answers, the
  /// pending snapshot is uploaded (or a new one is made). So the save
  /// arrives when the hub is back, not at the next automatic one, and while
  /// the hub is down the server is not disturbed.
  void _armRetry([DateTime? at]) {
    _retryTimer?.cancel();
    _retryTimer = Timer(config.uploadRetry, () async {
      _retryTimer = null;
      if (_stopRequested || _finalizing || _lockProblem != null) return;
      try {
        await _client.space(_space);
      } on Object {
        _armRetry(at);
        return;
      }
      if (_stopRequested || _lockProblem != null || _retryTimer != null) return;
      if (_state != SessionState.running || _saving || _upload != null) return;
      if (engine.state.loadPending(_space) != null) {
        _startUpload(at ?? DateTime.now());
      } else {
        unawaited(_saveCycle());
      }
    });
  }

  static bool _hubDown(Object e) => e is HubUnreachable || e is TransferStalled;

  /// Next automatic save in `config.autosaveEvery` (one timer at a time,
  /// re-armed at every firing: the period can change from the hub).
  void _armAutosave() {
    _autosaveTimer?.cancel();
    final every = config.autosaveEvery;
    _nextAutosave = DateTime.now().add(every);
    _autosaveTimer = Timer(every, () {
      _armAutosave();
      _tick();
    });
  }

  void _tick() {
    // one cycle at a time, and never while the previous one is uploading
    if (_saving || _upload != null || _state != SessionState.running) return;
    unawaited(_saveCycle().then((_) => _refreshHub()));
  }

  /// Applies the space's `sessions` settings, if they are followed and if
  /// the hub sends them.
  void _applyHub(SpaceDetails d) {
    final s = d.settings;
    if (!followHub || s == null) return;
    final next = config.withHub(s.sessions);
    if (next.sameAs(config)) return;
    final periodChanged = next.autosaveEvery != config.autosaveEvery;
    final wasAutostop = autostop;
    config = next;
    if (periodChanged && _autosaveTimer != null && _autosaveTimer!.isActive) _armAutosave();
    _autostopChanged(wasAutostop);
    _emit(SettingsApplied(next));
  }

  /// Re-reads the settings after an automatic save. An error does not
  /// count: the ones already held stay (the hub may be down).
  Future<void> _refreshHub() async {
    if (!followHub || _state == SessionState.ended || _state == SessionState.failed) return;
    try {
      _applyHub(await _client.space(_space));
    } on Object {
      // retry at the next save
    }
  }

  /// Save requested by the user.
  SaveRequest saveNow() {
    if (_state != SessionState.running && _state != SessionState.saving) {
      return SaveRequest.notRunning;
    }
    if (_saving || _upload != null) {
      _manualQueued = true;
      return SaveRequest.queued;
    }
    unawaited(_saveCycle());
    return SaveRequest.started;
  }

  Future<void> _saveCycle() {
    if (_finalizing) return Future.value();
    final f = _runSaveCycle();
    _cycle = f;
    return f.whenComplete(() {
      if (identical(_cycle, f)) _cycle = null;
    });
  }

  /// The server ended, or is writing its last save: what is on disk now can be
  /// half old and half new. The upload that follows takes the real files.
  bool _closing(ServerProcess p) => !p.running || _stopRequested || _serverStopping;

  Future<void> _runSaveCycle() async {
    final proc = _proc;
    if (proc == null || !proc.running) return;
    // a new snapshot replaces the one that was being retried
    _retryTimer?.cancel();
    _retryTimer = null;
    _saving = true;
    _setState(SessionState.saving);
    var saveOff = false;
    Snapshot? snap;
    DateTime? at;
    try {
      // the hub before the server: if it does not answer the server does not
      // go into save-off (the snapshot asks the hub for the base, and with the
      // hub down the retry wait would keep the world without saves)
      await _client.space(_space);
      if (!proc.running) return;
      await proc.send('save-off');
      saveOff = true;
      final c = _flush = Completer<bool>();
      final bool confirmed;
      try {
        await proc.send('save-all flush');
        confirmed = await _waitFlush(c);
      } finally {
        _flush = null;
      }
      if (!confirmed) {
        if (!_stopRequested) _emit(const SessionWarning('saveNotConfirmed'));
        return;
      }
      await waitQuiet(engine.root, _ex, stable: config.quietStable, cap: config.quietCap);
      if (_closing(proc)) return;
      at = DateTime.now();
      try {
        snap = await engine.snapshot();
        // nothing changed since the last upload: the hub is up to date
        if (snap == null) _saves++;
      } on SyncException catch (e) {
        if (_closing(proc)) return;
        if (e.kind == SyncErrorKind.outboxNoSpace) {
          // no room for the outbox: upload directly, with the server
          // stopped. It counts as an upload in progress: stop(), the crash and
          // the final upload cancel it and wait for it to end, instead of
          // starting in parallel on the same base
          final done = _upload = Completer<void>();
          final ct = _uploadCt = CancelToken();
          try {
            final r = await engine.push(
              lock: _lock!,
              keepAlive: false,
              kind: GenerationKind.autosave,
              cancel: ct,
            );
            if (!ct.isCancelled) _saves++;
            if (r.generation != null && !ct.isCancelled) _emit(SavedToHub(r.generation!.n, at));
          } on Object {
            if (!ct.isCancelled) rethrow;
          } finally {
            _upload = null;
            _uploadCt = null;
            done.complete();
          }
        } else {
          _emit(SessionWarning('snapshotFailed', cause: e));
        }
      }
    } on Object catch (e) {
      _emit(SessionWarning('saveFailed', cause: e));
      if (_hubDown(e)) _armRetry();
    } finally {
      if (saveOff && proc.running) await _saveOn(proc);
      _saving = false;
      if (_state == SessionState.saving) _setState(SessionState.running);
      _armEmpty();
    }
    // with the server off (crash, or the session closing) the snapshot stays in
    // the outbox: the next push removes it and replaces it, from the real files
    if (snap != null && !_finalizing && !_closing(proc)) _startUpload(at!);
  }

  /// `save-on` after a save cycle, retried after each wait of
  /// [SessionConfig.saveOnRetry]: before, one failure left the server in
  /// save-off (nothing written to disk, a crash losing everything since)
  /// until the next autosave. A server stopping needs none: its console is
  /// closing, and the stop saves anyway.
  Future<void> _saveOn(ServerProcess proc) async {
    final waits = config.saveOnRetry;
    for (var i = 0; ; i++) {
      try {
        await proc.send('save-on');
        return;
      } on Object catch (e) {
        if (_stopRequested || _serverStopping || !proc.running) return;
        if (i >= waits.length) {
          _emit(SessionWarning('saveOnFailed', cause: e));
          return;
        }
        await Future<void>.delayed(waits[i]);
        if (_stopRequested || _serverStopping || !proc.running) return;
      }
    }
  }

  /// Waits for the save confirmation; the time restarts at every server
  /// line (a large world writes for a while).
  Future<bool> _waitFlush(Completer<bool> c) async {
    var deadline = DateTime.now().add(config.flushWait);
    while (!c.isCompleted) {
      final left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) return false;
      try {
        return await c.future.timeout(left);
      } on TimeoutException {
        final rearmed = _lastLine.add(config.flushWait);
        if (rearmed.isAfter(deadline)) {
          deadline = rearmed;
        } else {
          return false;
        }
      }
    }
    return c.future;
  }

  void _startUpload(DateTime at) {
    final done = _upload = Completer<void>();
    final ct = _uploadCt = CancelToken();
    unawaited(() async {
      try {
        final r = await engine.pushSnapshot(
          lock: _lock!,
          keepAlive: false,
          cancel: ct,
          kind: GenerationKind.autosave,
        );
        if (!ct.isCancelled) _saves++;
        if (r?.generation != null && !ct.isCancelled) _emit(SavedToHub(r!.generation!.n, at));
        if (r != null && r.kept.isNotEmpty) {
          _emit(SessionWarning('unreadableKept', paths: r.kept));
        }
      } on Object catch (e) {
        if (!ct.isCancelled) {
          if (e is SyncException && e.kind == SyncErrorKind.hubDiskFull) {
            _emit(const SessionAlert('hubDiskFull'));
          }
          _emit(SessionWarning('uploadFailed', cause: e));
          if (_hubDown(e)) _armRetry(at);
        }
      } finally {
        _upload = null;
        _uploadCt = null;
        done.complete();
        if (_manualQueued && _state == SessionState.running) {
          _manualQueued = false;
          unawaited(_saveCycle());
        }
      }
    }());
  }

  /// Ends the wait for the save confirmation, if it is still pending.
  void _abortFlush() {
    final c = _flush;
    if (c != null && !c.isCompleted) c.complete(false);
  }

  Future<void> _cancelUpload() async {
    final u = _upload;
    if (u == null) return;
    _uploadCt?.cancel();
    await u.future;
  }

  /// The server is off: waits for the end of the save cycle in progress, which
  /// then uploads nothing, and cancels the upload. The next push is alone on
  /// its base.
  Future<void> _endCycle() async {
    _uploadCt?.cancel();
    final cycle = _cycle;
    if (cycle != null) await cycle.catchError((Object _) {});
    await _cancelUpload();
  }

  /// Command from the console: `stop` becomes a clean shutdown of the session.
  Future<void> send(String command) async {
    final c = command.trim();
    if (c == 'stop') return stop();
    final p = _proc;
    if (p == null || !p.running) throw StateError('server not running');
    await p.send(c);
  }

  /// Clean shutdown: cancels the upload in progress, stops the server; the
  /// final upload happens with the server off, from the real files.
  Future<void> stop() async {
    if (_stopRequested) return;
    _stopRequested = true;
    _manualQueued = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    _setState(SessionState.stopping);
    _abortFlush();
    await _cancelUpload();
    final p = _proc;
    if (p != null && p.running) await p.stop();
  }

  void _onLockProblem(SyncException? reason) {
    if (_lockProblem != null) return;
    final kind = reason?.kind == SyncErrorKind.spaceGone ? 'spaceGone' : 'lockLost';
    _lockProblem = kind;
    _emit(SessionAlert(kind));
    unawaited(stop());
  }

  Future<void> _finalPush() async {
    _setState(SessionState.finalPush);
    // no new cycles or uploads; the one in progress (even after a crash,
    // without stop()) finishes before touching the outbox
    _finalizing = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    _abortFlush();
    await _endCycle();
    // with the hub down, retry every [SessionConfig.uploadRetry] until the
    // lock would expire (the keeper stays active): if the hub returns in time
    // the world arrives and only then is the lock released
    final until = DateTime.now().add(Duration(milliseconds: _lock!.ttlMs));
    while (true) {
      try {
        await engine.clearOutbox();
        final r = await engine.push(
          lock: _lock!,
          keepAlive: false,
          message: AutoMessage.sessionEnd,
        );
        if (r.generation != null) _emit(SavedToHub(r.generation!.n, DateTime.now()));
        if (r.kept.isNotEmpty) _emit(SessionWarning('unreadableKept', paths: r.kept));
        return;
      } on Object catch (e) {
        // hub down: retry while holding the lock (the keeper is still active)
        if (_hubDown(e) &&
            _lockProblem == null &&
            DateTime.now().add(config.uploadRetry).isBefore(until)) {
          await Future<void>.delayed(config.uploadRetry);
          if (_lockProblem == null) continue;
        }
        // the world stays on this PC: the next session will upload it
        _finalPushFailed = _lockProblem == null;
        _emit(SessionWarning('finalPushFailed', cause: e));
        if (e is SyncException && e.kind == SyncErrorKind.hubDiskFull) {
          _emit(const SessionAlert('hubDiskFull'));
        }
        return;
      }
    }
  }
}
