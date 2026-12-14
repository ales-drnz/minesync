// Sessione di gioco: chi ospita prende il lock, porta la copia locale alla
// testa dell'hub, avvia il server, salva periodicamente sull'hub senza
// fermare il gioco e alla fine carica lo stato e rilascia il lock.
//
// Salvataggio automatico: save-off → save-all flush → conferma del server →
// attesa che i file si fermino → istantanea nell'outbox → save-on, subito;
// il caricamento verso l'hub avviene dopo, in background, e non si
// sovrappone mai al ciclo successivo.
import 'dart:async';
import 'dart:collection';

import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';

import 'server_process.dart';

/// Stato della sessione.
enum SessionState {
  idle,

  /// Lock, caricamento delle modifiche lasciate in sospeso, pull.
  syncing,

  /// Server avviato, in attesa di "Done".
  starting,
  running,

  /// Ciclo di salvataggio (server in save-off).
  saving,
  stopping,

  /// Caricamento finale sull'hub.
  finalPush,
  ended,
  failed,
}

/// Eventi per le interfacce.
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

/// Stato salvato sull'hub: generazione e ora dell'istantanea.
final class SavedToHub extends SessionEvent {
  const SavedToHub(this.generation, this.at);
  final int generation;
  final DateTime at;
}

/// Problema che non ferma la sessione (salvataggio saltato, hub non
/// raggiungibile, file illeggibili...). [code] è stabile, [cause] per i log.
final class SessionWarning extends SessionEvent {
  const SessionWarning(this.code, {this.cause, this.paths = const []});
  final String code;
  final Object? cause;
  final List<String> paths;
}

/// Problema grave e persistente da mostrare finché la sessione dura.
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

/// Esito di una richiesta di salvataggio manuale.
enum SaveRequest { started, queued, notRunning }

/// Le impostazioni `sessions` dell'hub sono cambiate (lette all'avvio e a
/// ogni salvataggio automatico, con [Session.followHub]).
final class SettingsApplied extends SessionEvent {
  const SettingsApplied(this.config);
  final SessionConfig config;
}

/// Parametri della sessione. I default sono quelli di fabbrica dell'hub
/// (Admin › Sessioni, [SessionSettings]); con [Session.followHub] la
/// sessione usa quelli effettivi dello spazio.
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
  });

  final Duration autosaveEvery;

  /// Spegnimento dopo tanto tempo senza giocatori; null = mai.
  final Duration? emptyStopAfter;

  /// Spegnimento automatico acceso di default (la sessione può cambiarlo
  /// in corsa, vedi [Session.autostop]).
  final bool autostop;

  /// Riavvii automatici dopo un crash.
  final int maxRestarts;

  /// Questa configurazione con i valori `sessions` dell'hub (salvataggio
  /// automatico, spegnimento, riavvii); il resto resta com'è.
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
  );

  /// Stessi valori che contano per chi gioca.
  bool sameAs(SessionConfig o) =>
      autosaveEvery == o.autosaveEvery &&
      emptyStopAfter == o.emptyStopAfter &&
      autostop == o.autostop &&
      maxRestarts == o.maxRestarts;

  /// Attesa della conferma del salvataggio, riarmata a ogni riga del server.
  final Duration flushWait;

  /// I file devono restare fermi così a lungo prima dell'istantanea.
  final Duration quietStable;
  final Duration quietCap;

  /// Righe di console tenute in memoria per chi apre la vista dopo.
  final int consoleLines;

  /// Dopo un caricamento fallito perché l'hub non risponde, ogni quanto si
  /// riprova l'istantanea in attesa (senza aspettare il salvataggio dopo).
  final Duration uploadRetry;
}

/// Sessione di gioco su uno spazio.
final class Session {
  Session({
    required this.engine,
    required this.launch,
    required this.parse,
    this.config = const SessionConfig(),
    this.followHub = false,
    this.clientVersion = '0.1.7',
    this.address,
    this.port,
  });

  final SyncEngine engine;
  final ServerLauncher launch;
  final LineParser parse;

  /// Parametri in uso. Con [followHub] cambiano quando l'hub dice altro.
  SessionConfig config;

  /// Usa le impostazioni `sessions` effettive dello spazio (`GET
  /// /spaces/{id}`), lette all'avvio e dopo ogni salvataggio automatico.
  final bool followHub;
  final String clientVersion;
  String? address;

  /// Porta del server per i giocatori (si sa dopo il pull, da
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

  /// Ultime righe della console.
  final console = ListQueue<ServerLine>();

  /// Scelta locale sullo spegnimento automatico per questa sessione; null =
  /// quella di [config] (cioè dell'hub con [followHub]).
  bool? autostopOverride;

  /// Spegnimento automatico quando il server è vuoto (modificabile in corsa:
  /// assegnarlo vale come scelta locale e vince sull'hub).
  bool get autostop => autostopOverride ?? config.autostop;
  set autostop(bool v) {
    final was = autostop;
    autostopOverride = v;
    _autostopChanged(was);
  }

  DateTime? _nextAutosave;

  /// Quando scatta il prossimo salvataggio automatico (null se il server
  /// non è in gioco).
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

  /// Da quando il server in gioco è vuoto (null se c'è qualcuno o se il
  /// server non è in gioco).
  DateTime? _emptySince;

  /// Nuovo tentativo di caricare l'istantanea in attesa (hub irraggiungibile).
  Timer? _retryTimer;

  bool _saving = false;
  bool _manualQueued = false;

  /// Ciclo di salvataggio in corso (save-all, istantanea): il caricamento
  /// finale lo aspetta, così non partono due push sulla stessa base.
  Future<void>? _cycle;

  /// Il caricamento finale è iniziato: nessun ciclo o caricamento nuovo.
  bool _finalizing = false;

  /// Il caricamento finale non è riuscito: il mondo vero è solo su questo PC
  /// e il lock non si rilascia (vedi [run]).
  bool _finalPushFailed = false;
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
    // pronto o non più pronto: l'hub lo sa subito (prova della porta)
    final ready = s == SessionState.running || s == SessionState.saving;
    if (ready != wasReady) _keeper?.beatNow();
  }

  LockInfo _info() => LockInfo(
    client: 'minesync/$clientVersion',
    action: 'play',
    players: _players.toList(),
    port: port,
    address: address,
    // la porta si prova solo con il server in ascolto (non mentre parte o
    // riparte dopo un crash)
    ready: _state == SessionState.running || _state == SessionState.saving,
    saves: _saves,
  );

  /// Salvataggi automatici riusciti (anche senza niente da caricare): va
  /// nel lock, così l'hub sa che la sessione salva anche quando il mondo è
  /// fermo e non nascono generazioni nuove.
  int _saves = 0;

  /// Esegue l'intera sessione. Restituisce quando è finita; lancia se non è
  /// potuta partire (lock di un altro, modifiche locali divergenti...).
  Future<void> run({bool discardLocal = false}) async {
    _setState(SessionState.syncing);
    // modifiche locali divergenti: si scopre prima di prendere il lock, che
    // altrimenti verrebbe preso e rilasciato (una partita fantasma per
    // l'hub). Vale anche con un'istantanea in attesa: se l'hub è andato
    // avanti, i file locali che la contengono sono divergenti allo stesso
    // modo.
    if (!discardLocal) {
      try {
        await engine.checkPull();
      } on SyncException catch (e) {
        if (e.kind == SyncErrorKind.dirtyLocal && e.diverged) {
          _setState(SessionState.failed);
          rethrow;
        }
      } on Object {
        // hub irraggiungibile o altro: lo dirà il giro normale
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
      // con il caricamento finale fallito il lock resta: scade da solo e gli
      // altri vedono la partita «non risponde» invece di un mondo libero ma
      // vecchio. La prossima sessione di questo PC carica i file rimasti.
      if (_lockProblem == null && !_finalPushFailed) {
        try {
          await _client.releaseLock(_space, _lock!.token);
        } on Object catch (e) {
          // hub irraggiungibile proprio alla fine: si riprova finché il lock
          // non scadrebbe, così gli altri non vedono una partita fantasma e
          // poi «non risponde» dopo una chiusura normale
          if (e is HubUnreachable || e is TransferStalled) unawaited(_releaseLater(_lock!));
        }
      }
      _setState(failed || _crashedOut ? SessionState.failed : SessionState.ended);
      await _events.close();
    }
  }

  bool _crashedOut = false;

  Future<void> _releaseLater(LockGrant lock) async {
    final until = DateTime.now().add(Duration(milliseconds: lock.ttlMs));
    while (DateTime.now().isBefore(until)) {
      await Future<void>.delayed(config.uploadRetry);
      try {
        await _client.releaseLock(_space, lock.token);
        return;
      } on HubUnreachable {
        continue;
      } on TransferStalled {
        continue;
      } on Object {
        return; // lock già scaduto o preso da altri: niente da rilasciare
      }
    }
  }

  /// Prima del gioco: istantanea rimasta in sospeso, modifiche locali non
  /// divergenti (caricate), poi pull della testa.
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
      await engine.pull(discardLocal: discardLocal);
    } on SyncException catch (e) {
      if (e.kind != SyncErrorKind.dirtyLocal || e.diverged) rethrow;
      // l'ultimo caricamento non era arrivato: lo si fa adesso
      await engine.push(lock: _lock!, keepAlive: false, message: AutoMessage.recovered);
      await engine.pull();
    }
  }

  Future<void> _runServer() async {
    while (true) {
      // uno stop (o un lock perso) arrivato senza un server vivo, prima del
      // primo avvio o durante il push dopo un crash, vale lo stesso
      if (_stopRequested || _lockProblem != null) return;
      _setState(SessionState.starting);
      _serverStopping = false;
      final proc = _proc = await launch();
      // stop arrivato mentre il server partiva: stop() non lo vedeva ancora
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
      // /stop dato da un operatore dentro il gioco: arresto voluto, non crash
      if (_serverStopping && end.exitCode == 0) return;

      // crash: si mette al sicuro lo stato attuale, poi si riavvia se si può
      final restarting = _restarts < config.maxRestarts;
      _emit(ServerCrashed(end.exitCode, restarting: restarting));
      await _cancelUpload();
      try {
        await engine.clearOutbox();
        await engine.push(lock: _lock!, keepAlive: false, message: AutoMessage.afterCrash);
      } on Object catch (e) {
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
        // /stop dato in gioco: l'arresto passa comunque dal processo, così il
        // guard sorveglia la grazia e chiude la console (uno script con
        // `pause` alla fine, come i run.bat di Forge, altrimenti non esce)
        final p = _proc;
        if (first && !_stopRequested && p != null && p.running) unawaited(p.stop());
      case null:
        break;
    }
  }

  /// Spegnimento quando il server è vuoto da `config.emptyStopAfter`. Si
  /// riarma quando cambiano i giocatori, la scelta sullo spegnimento o le
  /// impostazioni dell'hub, e alla fine di ogni salvataggio: se il tempo
  /// scade durante un salvataggio, il server si ferma appena finisce.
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

  /// Lo spegnimento automatico riacceso conta da adesso: il server non si
  /// ferma di colpo solo perché era vuoto da tempo.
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

  /// L'hub non rispondeva durante un salvataggio: ogni [SessionConfig.uploadRetry]
  /// lo si sonda con una richiesta leggera e, appena risponde, si carica
  /// l'istantanea rimasta in attesa (o se ne fa una nuova). Così il
  /// salvataggio arriva quando l'hub torna, non a quello automatico dopo, e
  /// finché l'hub è giù il server non viene disturbato.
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

  /// Prossimo salvataggio automatico tra `config.autosaveEvery` (un timer
  /// alla volta, riarmato a ogni scatto: il periodo può cambiare dall'hub).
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
    // un ciclo alla volta, e mai mentre si carica il precedente
    if (_saving || _upload != null || _state != SessionState.running) return;
    unawaited(_saveCycle().then((_) => _refreshHub()));
  }

  /// Applica le impostazioni `sessions` dello spazio, se le si segue e se
  /// l'hub le manda.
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

  /// Rilegge le impostazioni dopo un salvataggio automatico. Un errore non
  /// conta: si resta con quelle che si hanno (l'hub può essere giù).
  Future<void> _refreshHub() async {
    if (!followHub || _state == SessionState.ended || _state == SessionState.failed) return;
    try {
      _applyHub(await _client.space(_space));
    } on Object {
      // si riprova al prossimo salvataggio
    }
  }

  /// Salvataggio chiesto dall'utente.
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

  Future<void> _runSaveCycle() async {
    final proc = _proc;
    if (proc == null || !proc.running) return;
    // un'istantanea nuova sostituisce quella che si stava riprovando
    _retryTimer?.cancel();
    _retryTimer = null;
    _saving = true;
    _setState(SessionState.saving);
    var saveOff = false;
    Snapshot? snap;
    DateTime? at;
    try {
      // l'hub prima del server: se non risponde il server non va in save-off
      // (l'istantanea chiede la base all'hub, e con l'hub giù l'attesa dei
      // tentativi terrebbe il mondo senza salvataggi)
      await _client.space(_space);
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
      at = DateTime.now();
      try {
        snap = await engine.snapshot();
        // niente di cambiato rispetto a quanto già caricato: l'hub è in pari
        if (snap == null) _saves++;
      } on SyncException catch (e) {
        if (e.kind == SyncErrorKind.outboxNoSpace) {
          // niente spazio per l'outbox: si carica direttamente, a server
          // fermo. Conta come caricamento in corso: stop(), il crash e il
          // caricamento finale lo annullano e ne aspettano la fine, invece di
          // partire in parallelo sulla stessa base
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
      if (saveOff && proc.running) {
        try {
          await proc.send('save-on');
        } on Object catch (e) {
          // a server in arresto la console è già chiusa, e lo stop salva
          // comunque
          if (!_stopRequested && !_serverStopping) _emit(SessionWarning('saveOnFailed', cause: e));
        }
      }
      _saving = false;
      if (_state == SessionState.saving) _setState(SessionState.running);
      _armEmpty();
    }
    // a sessione in chiusura l'istantanea resta nell'outbox: la toglie e la
    // sostituisce il caricamento finale, dai file veri
    if (snap != null && !_finalizing) _startUpload(at!);
  }

  /// Attende la conferma del salvataggio; il tempo riparte a ogni riga del
  /// server (un mondo grande scrive per un po').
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

  /// Chiude l'attesa della conferma del salvataggio, se c'è ancora.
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

  /// Comando dalla console: `stop` diventa un arresto pulito della sessione.
  Future<void> send(String command) async {
    final c = command.trim();
    if (c == 'stop') return stop();
    final p = _proc;
    if (p == null || !p.running) throw StateError('server not running');
    await p.send(c);
  }

  /// Arresto pulito: annulla il caricamento in corso, ferma il server; il
  /// caricamento finale avviene a server spento, dai file veri.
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
    // niente più cicli né caricamenti nuovi; quello in corso (anche dopo un
    // crash, senza stop()) finisce prima di toccare l'outbox
    _finalizing = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    _abortFlush();
    _uploadCt?.cancel();
    final cycle = _cycle;
    if (cycle != null) await cycle.catchError((Object _) {});
    await _cancelUpload();
    // con l'hub giù si riprova ogni [SessionConfig.uploadRetry] finché il
    // lock non scadrebbe (il keeper resta attivo): se l'hub torna in tempo
    // il mondo arriva e solo dopo il lock si rilascia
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
        // hub giù: si riprova tenendo il lock (il keeper è ancora attivo)
        if (_hubDown(e) &&
            _lockProblem == null &&
            DateTime.now().add(config.uploadRetry).isBefore(until)) {
          await Future<void>.delayed(config.uploadRetry);
          if (_lockProblem == null) continue;
        }
        // il mondo resta su questo PC: la prossima sessione lo caricherà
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
