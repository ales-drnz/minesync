// Texts of the session screen: state, saves, players, console, serious
// warnings and desktop notifications during play.
import 'package:ms_l10n/ms_l10n.dart';

abstract final class SessionStrings {
  static SessionStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  // state
  String get statusLabel;
  String get markSyncing;
  String get markStarting;
  String get markSaving;
  String get markStopping;
  String get markStopped;
  String get markEnded;
  String get markFailed;
  String headSyncing(String server);
  String get subSyncing;
  String headStarting(String server);
  String get subStarting;
  String headRunning(String server);
  String get subRunning;
  String get headSaving;
  String get subSaving;
  String get headUploading;
  String get subUploading;
  String headStopping(String server);
  String get subStopping;

  /// The final upload.
  String get subFinalPush;
  String headStopped(String server);
  String get subStopped;
  String get crashedOut;
  String headEnded(String server);
  String get subEnded;
  String headFailed(String server);
  String get headCancelled;
  String get subCancelled;
  String get headConflict;
  String get subConflict;
  String sinceStarted(String duration, String time);
  String endedAt(String time, String duration);
  String get stepsLabel;
  String get stepSync;
  String get stepStart;
  String get stepPlay;
  String get stepStop;
  String get stepUpload;
  String get saveNow;
  String get saveNowTip;
  String get saveQueued;
  String get stopAndSave;
  String get stopAndSaveTip;
  String get stopping;
  String get backToServer;

  // session panel
  String get panelSession;
  String get lastSave;
  String get nothingYet;
  String get nextSave;
  String inTime(String mmss);
  String get autostopTerm;
  String autostopValue(int minutes);
  String get autostopOff;

  /// Name of a transfer with the hub.
  String get downloading;
  String get uploading;
  String transferred(String done, String total);
  String files(int done, int total);
  String timeLeft(String duration);

  String get lagTitle;
  String lagText(double seconds);

  // addresses
  String get noAddress;

  // players
  String get nobodyYet;

  // server
  String get launchTerm;
  String get javaTerm;
  String get memoryTerm;
  String get portTerm;
  String get folderTerm;
  String get memoryFromScript;
  String get javaFromScript;

  // console
  String get consoleLabel;
  String get filterLabel;
  String get filterAll;
  String get filterWarn;
  String get filterErr;
  String get searchLabel;
  String get searchHint;
  String results(int n);
  String get copyLog;
  String get noLines;
  String liveLabel(int n);
  String get commandLabel;
  String get commandHint;
  String get send;
  String get quick;
  String note(String kind, List<Object?> args);

  // recent warnings
  String get panelNotices;
  String noticeText(String code, List<String> paths, Strings common);

  // serious warnings
  String lockLostTitle(String server);
  String lockLostText(String server);
  String spaceGoneTitle(String server);
  String spaceGoneText(String server);
  String get hubFullTitle;
  String get hubFullText;
  String get safeOnHub;
  String safeOnHubValue(String? time);
  String get onlyHere;

  /// [all]: the hub has nothing of it.
  String onlyHereValue(String folder, {bool all = false});
  String get whatToDo;
  String get lockLostTodo;
  String get copyDetails;
  String get hubLostTitle;
  String get hubLostText;
  String get hubBackTitle;

  /// Someone else took the server a moment before this «Play».
  String startedFirstTitle(String who);
  String get startedFirstText;
  String get hubBackText;

  // desktop notifications
  String get notifySaved;
  String notifyOpened(String who);
  String get notifyFree;
  String notifyCrashed(bool restarting);
  String notifyAlert(String kind, String server);
}

final class _It implements SessionStrings {
  const _It();
  @override
  String get statusLabel => 'Stato della sessione';
  @override
  String get markSyncing => 'Aggiornamento';
  @override
  String get markStarting => 'Avvio';
  @override
  String get markSaving => 'Salvataggio';
  @override
  String get markStopping => 'Arresto';
  @override
  String get markStopped => 'Arrestato';
  @override
  String get markEnded => 'Terminata';
  @override
  String get markFailed => 'Non avviata';
  @override
  String headSyncing(String server) => 'Preparazione di $server…';
  @override
  String get subSyncing =>
      'MineSync riserva il server per te e scarica gli aggiornamenti dall\'hub.';
  @override
  String headStarting(String server) => 'Avvio di $server…';
  @override
  String get subStarting => 'Server in avvio. I giocatori potranno entrare a breve.';
  @override
  String headRunning(String server) => '$server in esecuzione su questo PC';
  @override
  String get subRunning => 'I giocatori possono entrare.';
  @override
  String get headSaving => 'Salvataggio del mondo…';
  @override
  String get subSaving => 'Il gioco continua. Il server scrive su disco per qualche secondo.';
  @override
  String get headUploading => 'Caricamento del mondo sull\'hub…';
  @override
  String get subUploading =>
      'Il gioco continua. In caso di chiusura, il caricamento viene completato prima.';
  @override
  String headStopping(String server) => 'Chiusura di $server…';
  @override
  String get subStopping =>
      'Il server salva il mondo e si chiude, poi il mondo va sull\'hub. Non spegnere il PC.';
  @override
  String get subFinalPush =>
      'Il server è chiuso. Il mondo va sull\'hub, poi il server torna libero. Non spegnere il PC.';
  @override
  String headStopped(String server) => '$server arrestato';
  @override
  String get subStopped =>
      'La sessione su questo PC è finita. La cartella del mondo è rimasta com\'è.';
  @override
  String get crashedOut => 'Troppe chiusure impreviste: il riavvio automatico è sospeso.';
  @override
  String headEnded(String server) => '$server di nuovo libero';
  @override
  String get subEnded => 'Mondo salvato sull\'hub.';
  @override
  String headFailed(String server) => 'Impossibile avviare $server';
  @override
  String get headCancelled => 'Avvio annullato';
  @override
  String get subCancelled => 'Le modifiche locali restano su questo PC. L\'hub non è cambiato.';
  @override
  String get headConflict => 'Modifiche non salvate su questo PC';
  @override
  String get subConflict => 'Scegli cosa tenere prima di giocare.';
  @override
  String sinceStarted(String duration, String time) => 'da $duration (avviata alle $time)';
  @override
  String endedAt(String time, String duration) => 'alle $time, dopo $duration';
  @override
  String get stepsLabel => 'Fasi della sessione';
  @override
  String get stepSync => 'Download';
  @override
  String get stepStart => 'Avvio';
  @override
  String get stepPlay => 'In gioco';
  @override
  String get stepStop => 'Arresto';
  @override
  String get stepUpload => 'Caricamento';
  @override
  String get saveNow => 'Salva ora';
  @override
  String get saveNowTip => 'Salva ora e carica sull\'hub';
  @override
  String get saveQueued => 'Salvataggio al termine del caricamento in corso.';
  @override
  String get stopAndSave => 'Arresta e salva';
  @override
  String get stopAndSaveTip => 'Salva, carica sull\'hub e arresta il server';
  @override
  String get stopping => 'Arresto…';
  @override
  String get backToServer => 'Torna al server';
  @override
  String get panelSession => 'Sessione';
  @override
  String get lastSave => 'Ultimo salvataggio';
  @override
  String get nothingYet => 'nessuno finora';
  @override
  String get nextSave => 'Prossimo salvataggio';
  @override
  String inTime(String mmss) => 'tra $mmss';
  @override
  String get autostopTerm => 'Arresto automatico';
  @override
  String autostopValue(int minutes) => 'dopo $minutes min senza giocatori';
  @override
  String get autostopOff => 'disattivato';
  @override
  String get downloading => 'Download degli aggiornamenti dall\'hub';
  @override
  String get uploading => 'Caricamento sull\'hub';
  @override
  String transferred(String done, String total) => '$done di $total';
  @override
  String files(int done, int total) => 'file $done di $total';
  @override
  String timeLeft(String duration) => 'circa $duration';
  @override
  String get lagTitle => 'Server sovraccarico';
  @override
  String lagText(double seconds) =>
      'Ritardo di ${FormatStrings.of(Lang.it).decimal(seconds)} s: i giocatori possono notare scatti. Chiudi i '
      'programmi pesanti o riduci la distanza visiva.';
  @override
  String get noAddress => 'Indirizzo di questo PC non trovato. Controlla la rete.';
  @override
  String get nobodyYet => 'Nessun giocatore.';
  @override
  String get launchTerm => 'Avvio';
  @override
  String get javaTerm => 'Java';
  @override
  String get memoryTerm => 'Memoria';
  @override
  String get portTerm => 'Porta';
  @override
  String get folderTerm => 'Cartella';
  @override
  String get memoryFromScript => 'automatica';
  @override
  String get javaFromScript => 'automatico';
  @override
  String get consoleLabel => 'Console del server';
  @override
  String get filterLabel => 'Filtra per livello';
  @override
  String get filterAll => 'Tutto';
  @override
  String get filterWarn => 'Avvisi + errori';
  @override
  String get filterErr => 'Errori';
  @override
  String get searchLabel => 'Cerca nella console';
  @override
  String get searchHint => 'Cerca';
  @override
  String results(int n) => n == 1 ? '1 risultato' : '$n risultati';
  @override
  String get copyLog => 'Copia tutto il log';
  @override
  String get noLines => 'Nessuna riga';
  @override
  String liveLabel(int n) =>
      n == 1 ? '1 riga nuova, torna in fondo' : '$n righe nuove, torna in fondo';
  @override
  String get commandLabel => 'Comando per il server';
  @override
  String get commandHint => 'Comando, es. say ciao';
  @override
  String get send => 'Invia';
  @override
  String get quick => 'Comandi rapidi';
  @override
  String note(String kind, List<Object?> a) => switch (kind) {
    'starting' => _starting('Avvio', 'con Java', a, FormatStrings.of(Lang.it)),
    'ready' => '[MineSync] Server pronto: i giocatori possono entrare',
    'autosaved' => '[MineSync] Salvataggio automatico completato',
    'uploaded' => '[MineSync] Salvato sull\'hub',
    'crashed' =>
      '[MineSync] Il server si è chiuso in modo imprevisto (codice ${a.firstOrNull ?? '?'})',
    'stopping' => '[MineSync] Arresto: salvataggio, caricamento sull\'hub e rilascio del server',
    _ => '[MineSync]',
  };
  @override
  String get panelNotices => 'Note della sessione';
  @override
  String noticeText(String code, List<String> paths, Strings common) => switch (code) {
    'keptMine' => 'Le modifiche locali sono sull\'hub come nuova versione.',
    'localBackup' =>
      'I file locali sostituiti da quelli dell\'hub sono copiati in ${paths.firstOrNull ?? ''}.',
    'unreadableKept' =>
      '${paths.length} file in uso non ${paths.length == 1 ? 'letto' : 'letti'}: mantenuta la versione precedente '
          '(${paths.firstOrNull ?? ''}).',
    'autostop' => 'Nessun giocatore da tempo: server arrestato dopo il salvataggio.',
    _ => _capital(common.playWarning(code)),
  };
  @override
  String lockLostTitle(String server) => 'Controllo di $server perso: server arrestato';
  @override
  String lockLostText(String server) =>
      'Un altro PC ha forzato $server. Il server è stato arrestato subito per evitare due mondi '
      'diversi.';
  @override
  String spaceGoneTitle(String server) => '$server è stato eliminato dall\'hub';
  @override
  String spaceGoneText(String server) =>
      'Un admin ha eliminato $server durante la sessione. Il server è stato arrestato e la copia '
      'locale resta su questo PC.';
  @override
  String get hubFullTitle => 'Hub pieno: i salvataggi restano su questo PC';
  @override
  String get hubFullText => 'Il caricamento riprende quando un admin libera spazio sull\'hub.';
  @override
  String get safeOnHub => 'Al sicuro sull\'hub';
  @override
  String safeOnHubValue(String? time) => time == null
      ? 'l\'ultima versione prima di questa sessione'
      : 'tutto fino al salvataggio delle $time';
  @override
  String get onlyHere => 'Solo su questo PC';
  @override
  String onlyHereValue(String folder, {bool all = false}) =>
      '${all ? 'il mondo intero' : 'le modifiche successive'}, nella cartella $folder';
  @override
  String get whatToDo => 'Cosa fare';
  @override
  String get lockLostTodo =>
      'non riavviare. Contatta chi ha forzato: al prossimo avvio potrai scegliere se tenere o '
      'scartare queste modifiche';
  @override
  String get copyDetails => 'Copia dettagli';
  @override
  String get hubLostTitle => 'Hub non raggiungibile: il gioco continua';
  @override
  String get hubLostText =>
      'I salvataggi restano su questo PC e vengono caricati quando l\'hub torna raggiungibile. '
      'Se possibile, non chiudere MineSync fino ad allora.';
  @override
  String get hubBackTitle => 'Hub di nuovo raggiungibile';
  @override
  String startedFirstTitle(String who) => '$who ha avviato il server un attimo prima';
  @override
  String get startedFirstText =>
      'Puoi entrare con il suo indirizzo o farti avvisare quando il server è libero.';
  @override
  String get hubBackText => 'I salvataggi in attesa sono sull\'hub.';
  @override
  String get notifySaved => 'Salvato sull\'hub';
  @override
  String notifyOpened(String who) => '$who ha avviato il server. Puoi entrare.';
  @override
  String get notifyFree => 'Il server è libero.';
  @override
  String notifyCrashed(bool restarting) => restarting
      ? 'Il server si è chiuso in modo imprevisto. Riavvio in corso.'
      : 'Il server si è chiuso in modo imprevisto e non verrà riavviato automaticamente.';
  @override
  String notifyAlert(String kind, String server) => switch (kind) {
    'lockLost' => 'Controllo di $server perso: server arrestato.',
    'spaceGone' => '$server eliminato dall\'hub: server arrestato.',
    _ => 'Hub pieno: i salvataggi restano su questo PC.',
  };
}

final class _En implements SessionStrings {
  const _En();
  @override
  String get statusLabel => 'Session status';
  @override
  String get markSyncing => 'Updating';
  @override
  String get markStarting => 'Starting';
  @override
  String get markSaving => 'Saving';
  @override
  String get markStopping => 'Stopping';
  @override
  String get markStopped => 'Stopped';
  @override
  String get markEnded => 'Ended';
  @override
  String get markFailed => 'Not started';
  @override
  String headSyncing(String server) => 'Preparing $server…';
  @override
  String get subSyncing =>
      'MineSync reserves the server for you and downloads the updates from the hub.';
  @override
  String headStarting(String server) => 'Starting $server…';
  @override
  String get subStarting => 'Server starting. Players can join shortly.';
  @override
  String headRunning(String server) => '$server running on this PC';
  @override
  String get subRunning => 'Players can join.';
  @override
  String get headSaving => 'Saving the world…';
  @override
  String get subSaving => 'The game continues. The server writes to disk for a few seconds.';
  @override
  String get headUploading => 'Uploading the world to the hub…';
  @override
  String get subUploading =>
      'The game continues. If the server is closed, the upload completes first.';
  @override
  String headStopping(String server) => 'Closing $server…';
  @override
  String get subStopping =>
      'The server saves the world and closes, then the world goes to the hub. Keep the PC on.';
  @override
  String get subFinalPush =>
      'The server is closed. The world goes to the hub, then the server is free again. Keep the PC on.';
  @override
  String headStopped(String server) => '$server stopped';
  @override
  String get subStopped => 'The session on this PC is over. The world folder is untouched.';
  @override
  String get crashedOut => 'Too many unexpected closures: automatic restart is paused.';
  @override
  String headEnded(String server) => '$server is free again';
  @override
  String get subEnded => 'World saved to the hub.';
  @override
  String headFailed(String server) => 'Unable to start $server';
  @override
  String get headCancelled => 'Start cancelled';
  @override
  String get subCancelled => 'The local changes stay on this PC. The hub has not changed.';
  @override
  String get headConflict => 'Unsaved changes on this PC';
  @override
  String get subConflict => 'Choose what to keep before playing.';
  @override
  String sinceStarted(String duration, String time) => 'for $duration (started at $time)';
  @override
  String endedAt(String time, String duration) => 'at $time, after $duration';
  @override
  String get stepsLabel => 'Session steps';
  @override
  String get stepSync => 'Download';
  @override
  String get stepStart => 'Start';
  @override
  String get stepPlay => 'Playing';
  @override
  String get stepStop => 'Stop';
  @override
  String get stepUpload => 'Upload';
  @override
  String get saveNow => 'Save now';
  @override
  String get saveNowTip => 'Save now and upload to the hub';
  @override
  String get saveQueued => 'Save queued until the current upload finishes.';
  @override
  String get stopAndSave => 'Stop and save';
  @override
  String get stopAndSaveTip => 'Save, upload to the hub and stop the server';
  @override
  String get stopping => 'Stopping…';
  @override
  String get backToServer => 'Back to the server';
  @override
  String get panelSession => 'Session';
  @override
  String get lastSave => 'Last save';
  @override
  String get nothingYet => 'none yet';
  @override
  String get nextSave => 'Next save';
  @override
  String inTime(String mmss) => 'in $mmss';
  @override
  String get autostopTerm => 'Stop when empty';
  @override
  String autostopValue(int minutes) => 'after $minutes min';
  @override
  String get autostopOff => 'off';
  @override
  String get downloading => 'Downloading updates from the hub';
  @override
  String get uploading => 'Uploading to the hub';
  @override
  String transferred(String done, String total) => '$done of $total';
  @override
  String files(int done, int total) => 'file $done of $total';
  @override
  String timeLeft(String duration) => 'about $duration';
  @override
  String get lagTitle => 'Server overloaded';
  @override
  String lagText(double seconds) =>
      '${FormatStrings.of(Lang.en).decimal(seconds)} s behind: players may notice stutters. Close heavy programs or lower the '
      'view distance.';
  @override
  String get noAddress => 'Address of this PC not found. Check the network.';
  @override
  String get nobodyYet => 'No players.';
  @override
  String get launchTerm => 'Launch';
  @override
  String get javaTerm => 'Java';
  @override
  String get memoryTerm => 'Memory';
  @override
  String get portTerm => 'Port';
  @override
  String get folderTerm => 'Folder';
  @override
  String get memoryFromScript => 'automatic';
  @override
  String get javaFromScript => 'automatic';
  @override
  String get consoleLabel => 'Server console';
  @override
  String get filterLabel => 'Filter by level';
  @override
  String get filterAll => 'All';
  @override
  String get filterWarn => 'Warnings + errors';
  @override
  String get filterErr => 'Errors';
  @override
  String get searchLabel => 'Search the console';
  @override
  String get searchHint => 'Search';
  @override
  String results(int n) => n == 1 ? '1 result' : '$n results';
  @override
  String get copyLog => 'Copy the whole log';
  @override
  String get noLines => 'No lines';
  @override
  String liveLabel(int n) => n == 1 ? '1 new line, jump to latest' : '$n new lines, jump to latest';
  @override
  String get commandLabel => 'Server command';
  @override
  String get commandHint => 'Command, e.g. say hi';
  @override
  String get send => 'Send';
  @override
  String get quick => 'Quick commands';
  @override
  String note(String kind, List<Object?> a) => switch (kind) {
    'starting' => _starting('Starting', 'with Java', a, FormatStrings.of(Lang.en)),
    'ready' => '[MineSync] Server ready: players can join',
    'autosaved' => '[MineSync] Autosave completed',
    'uploaded' => '[MineSync] Saved to the hub',
    'crashed' => '[MineSync] The server closed unexpectedly (code ${a.firstOrNull ?? '?'})',
    'stopping' => '[MineSync] Stopping: saving, uploading to the hub and freeing the server',
    _ => '[MineSync]',
  };
  @override
  String get panelNotices => 'Session notes';
  @override
  String noticeText(String code, List<String> paths, Strings common) => switch (code) {
    'keptMine' => 'The local changes are on the hub as a new version.',
    'localBackup' =>
      'The local files replaced by the hub\'s are copied in ${paths.firstOrNull ?? ''}.',
    'unreadableKept' =>
      '${paths.length} ${paths.length == 1 ? 'file' : 'files'} in use could not be read: previous version kept '
          '(${paths.firstOrNull ?? ''}).',
    'autostop' => 'No players for a while: server stopped after saving.',
    _ => _capital(common.playWarning(code)),
  };
  @override
  String lockLostTitle(String server) => 'Control of $server lost: server stopped';
  @override
  String lockLostText(String server) =>
      'Another PC forced $server. The server was stopped immediately to avoid two different '
      'worlds.';
  @override
  String spaceGoneTitle(String server) => '$server was deleted from the hub';
  @override
  String spaceGoneText(String server) =>
      'An admin deleted $server during the session. The server was stopped and the local copy '
      'stays on this PC.';
  @override
  String get hubFullTitle => 'Hub full: saves stay on this PC';
  @override
  String get hubFullText => 'Uploads resume when an admin frees space on the hub.';
  @override
  String get safeOnHub => 'Safe on the hub';
  @override
  String safeOnHubValue(String? time) =>
      time == null ? 'the last version before this session' : 'everything up to the save at $time';
  @override
  String get onlyHere => 'Only on this PC';
  @override
  String onlyHereValue(String folder, {bool all = false}) =>
      '${all ? 'the whole world' : 'later changes'}, in the folder $folder';
  @override
  String get whatToDo => 'What to do';
  @override
  String get lockLostTodo =>
      'do not restart. Contact whoever forced it: on the next start you can choose whether to '
      'keep or discard these changes';
  @override
  String get copyDetails => 'Copy details';
  @override
  String get hubLostTitle => 'Hub not reachable: the game continues';
  @override
  String get hubLostText =>
      'Saves stay on this PC and are uploaded when the hub is reachable again. If possible, keep '
      'MineSync open until then.';
  @override
  String get hubBackTitle => 'Hub reachable again';
  @override
  String startedFirstTitle(String who) => '$who started the server a moment earlier';
  @override
  String get startedFirstText =>
      'You can join with their address or get notified when the server is free.';
  @override
  String get hubBackText => 'The pending saves are on the hub.';
  @override
  String get notifySaved => 'Saved to the hub';
  @override
  String notifyOpened(String who) => '$who started the server. You can join.';
  @override
  String get notifyFree => 'The server is free.';
  @override
  String notifyCrashed(bool restarting) => restarting
      ? 'The server closed unexpectedly. Restarting.'
      : 'The server closed unexpectedly and will not restart automatically.';
  @override
  String notifyAlert(String kind, String server) => switch (kind) {
    'lockLost' => 'Control of $server lost: server stopped.',
    'spaceGone' => '$server deleted from the hub: server stopped.',
    _ => 'Hub full: saves stay on this PC.',
  };
}

/// Startup note in the console:
/// «[MineSync] Starting with Java 21 (Fabric, 6.0 GB)».
/// [a]: startup used, Java version, memory in MiB.
String _starting(String word, String withJava, List<Object?> a, FormatStrings f) {
  final extra = [
    if (a.isNotEmpty && a[0] != null) '${a[0]}',
    if (a.length > 2 && a[2] != null) f.memory(a[2]! as int),
  ];
  return [
    '[MineSync] $word',
    if (a.length > 1 && a[1] != null) '$withJava ${a[1]}',
    if (extra.isNotEmpty) '(${extra.join(', ')})',
  ].join(' ');
}

String _capital(String t) => t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
