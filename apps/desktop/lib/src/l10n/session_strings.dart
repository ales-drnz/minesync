// Texts of the session screen: state, saves, players, console, serious
// warnings and desktop notifications during play.
import 'package:ms_l10n/ms_l10n.dart';

abstract final class SessionStrings {
  static SessionStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  // server tabs

  // state
  String get statusLabel;
  String get pillSyncing;
  String get pillStarting;
  String get pillRunning;
  String get pillSaving;
  String pillUploading(int percent);
  String get pillStopping;
  String get pillFinalPush;
  String get pillStopped;
  String get pillEnded;
  String get pillFailed;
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
  String get headStopped;
  String subStopped(String server);
  String headEnded(String server);
  String get subEnded;
  String get subEndedNotUploaded;
  String headFailed(String server);
  String get headConflict;
  String get subConflict;
  String sinceStarted(String duration, String time);
  String get stepsLabel;
  String get stepSync;
  String get stepStart;
  String get stepPlay;
  String get stepSave;
  String get stepHub;
  String get stepStop;
  String get saveNow;
  String get saveNowTip;
  String get saveQueued;
  String get stopAndSave;
  String get stopAndSaveTip;
  String get stopping;
  String get backToServer;

  // session panel
  String get panelSession;
  String get onHub;
  String uploadingValue(int percent);
  String get nothingYet;
  String get nextSave;
  String inTime(String mmss);
  String get autostopTerm;
  String autostopValue(int minutes);
  String get autostopOff;
  String uploadMeta(String done, String total, String speed);
  String timeLeft(String duration);
  String get uploadProgress;

  /// Pill of the «Update» phase while downloading, with the percentage.
  String pillSyncingPercent(int percent);
  String get downloadProgress;
  String downloadFiles(int done, int total);
  String get lagTitle;
  String lagText(double seconds);

  // addresses
  String get panelAddress;
  String get directIp;
  String copyAddress(String a);
  String get noAddress;

  // players
  String get panelOnline;
  String playersCount(int n, int? max);
  String since(String duration);
  String get nobodyYet;
  String avatarOf(String name);

  // server
  String get panelServer;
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
  String onlyHereValue(String folder);
  String get whatToDo;
  String get lockLostTodo;
  String get details;
  String get detailsLabel;
  String get hubLostTitle;
  String get hubLostText;
  String get hubLostKeepOpen;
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

  // times
}

final class _It implements SessionStrings {
  const _It();
  @override
  String get statusLabel => 'Stato della sessione';
  @override
  String get pillSyncing => 'Aggiornamento';
  @override
  String get pillStarting => 'Avvio';
  @override
  String get pillRunning => 'In gioco';
  @override
  String get pillSaving => 'Salvataggio';
  @override
  String pillUploading(int percent) => 'Caricamento $percent%';
  @override
  String get pillStopping => 'Arresto';
  @override
  String get pillFinalPush => 'Caricamento';
  @override
  String get pillStopped => 'Arrestato';
  @override
  String get pillEnded => 'Terminata';
  @override
  String get pillFailed => 'Non avviata';
  @override
  String headSyncing(String server) => 'Preparazione di $server…';
  @override
  String get subSyncing => 'Acquisizione del server e download degli aggiornamenti dall\'hub.';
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
      'Salvataggio, caricamento sull\'hub e rilascio del server. Non spegnere il PC.';
  @override
  String get headStopped => 'Server arrestato';
  @override
  String subStopped(String server) => 'Il controllo di $server è passato a un altro PC.';
  @override
  String headEnded(String server) => '$server di nuovo libero';
  @override
  String get subEnded => 'Mondo salvato sull\'hub.';
  @override
  String get subEndedNotUploaded =>
      'Ultimo salvataggio rimasto su questo PC: verrà caricato alla prossima partita.';
  @override
  String headFailed(String server) => 'Impossibile avviare $server';
  @override
  String get headConflict => 'Modifiche non salvate su questo PC';
  @override
  String get subConflict => 'Scegli cosa tenere prima di giocare.';
  @override
  String sinceStarted(String duration, String time) => 'da $duration (avviata alle $time)';
  @override
  String get stepsLabel => 'Fasi della sessione';
  @override
  String get stepSync => 'Aggiornamento';
  @override
  String get stepStart => 'Avvio';
  @override
  String get stepPlay => 'In gioco';
  @override
  String get stepSave => 'Salvataggio';
  @override
  String get stepHub => 'Caricamento';
  @override
  String get stepStop => 'Arresto';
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
  String get onHub => 'Sull\'hub';
  @override
  String uploadingValue(int percent) => 'in caricamento… $percent%';
  @override
  String get nothingYet => 'nessun salvataggio';
  @override
  String get nextSave => 'Prossimo salvataggio';
  @override
  String inTime(String mmss) => 'tra $mmss';
  @override
  String get autostopTerm => 'Arresto automatico';
  @override
  String autostopValue(int minutes) => '$minutes min senza giocatori';
  @override
  String get autostopOff => 'disattivato';
  @override
  String uploadMeta(String done, String total, String speed) => '$done di $total, $speed/s';
  @override
  String timeLeft(String duration) => 'circa $duration';
  @override
  String get uploadProgress => 'Caricamento sull\'hub';
  @override
  String pillSyncingPercent(int percent) => 'Aggiornamento $percent%';
  @override
  String get downloadProgress => 'Download degli aggiornamenti dall\'hub';
  @override
  String downloadFiles(int done, int total) => 'file $done di $total';
  @override
  String get lagTitle => 'Server sovraccarico';
  @override
  String lagText(double seconds) =>
      'Ritardo di ${FormatStrings.of(Lang.it).decimal(seconds)} s: i giocatori possono notare scatti. Chiudi i '
      'programmi pesanti o riduci la distanza visiva.';
  @override
  String get panelAddress => 'Come entrare';
  @override
  String get directIp => 'IP diretto';
  @override
  String copyAddress(String a) => 'Copia indirizzo $a';
  @override
  String get noAddress => 'Indirizzo di questo PC non trovato. Controlla la rete.';
  @override
  String get panelOnline => 'Online';
  @override
  String playersCount(int n, int? max) => max == null ? '$n' : '$n / $max';
  @override
  String since(String duration) => 'da $duration';
  @override
  String get nobodyYet => 'Nessun giocatore.';
  @override
  String avatarOf(String name) => 'Avatar di $name';
  @override
  String get panelServer => 'Server';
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
    'recovered' => '[MineSync] Modifiche locali in sospeso caricate',
    _ => '[MineSync]',
  };
  @override
  String get panelNotices => 'Note della sessione';
  @override
  String noticeText(String code, List<String> paths, Strings common) => switch (code) {
    'keptMine' => 'Le modifiche locali sono sull\'hub come nuova versione.',
    'unreadableKept' =>
      '${paths.length} file in uso non letti: mantenuta la versione precedente '
          '(${paths.firstOrNull ?? ''}).',
    'autostop' => 'Nessun giocatore da tempo: server arrestato dopo il salvataggio.',
    _ => common.playWarning(code),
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
  String get hubFullText =>
      'Il gioco continua. Il caricamento riprende quando un admin libera spazio sull\'hub.';
  @override
  String get safeOnHub => 'Al sicuro sull\'hub';
  @override
  String safeOnHubValue(String? time) => time == null
      ? 'l\'ultima versione prima di questa sessione'
      : 'tutto fino al salvataggio delle $time';
  @override
  String get onlyHere => 'Solo su questo PC';
  @override
  String onlyHereValue(String folder) => 'le modifiche successive, nella cartella $folder';
  @override
  String get whatToDo => 'Cosa fare';
  @override
  String get lockLostTodo =>
      'non riavviare. Contatta chi ha forzato: al prossimo avvio potrai scegliere se tenere o '
      'scartare queste modifiche.';
  @override
  String get details => 'Dettagli';
  @override
  String get detailsLabel => 'Copia i dettagli per un admin';
  @override
  String get hubLostTitle => 'Hub non raggiungibile: il gioco continua';
  @override
  String get hubLostText =>
      'La partita può continuare. I salvataggi restano su questo PC e vengono caricati quando '
      'l\'hub torna raggiungibile.';
  @override
  String get hubLostKeepOpen =>
      'Se possibile, non chiudere MineSync finché l\'hub non torna raggiungibile.';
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
  String get pillSyncing => 'Updating';
  @override
  String get pillStarting => 'Starting';
  @override
  String get pillRunning => 'Playing';
  @override
  String get pillSaving => 'Saving';
  @override
  String pillUploading(int percent) => 'Uploading $percent%';
  @override
  String get pillStopping => 'Stopping';
  @override
  String get pillFinalPush => 'Uploading';
  @override
  String get pillStopped => 'Stopped';
  @override
  String get pillEnded => 'Ended';
  @override
  String get pillFailed => 'Not started';
  @override
  String headSyncing(String server) => 'Preparing $server…';
  @override
  String get subSyncing => 'Taking control of the server and downloading updates from the hub.';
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
  String get subStopping => 'Saving, uploading to the hub and freeing the server. Keep the PC on.';
  @override
  String get headStopped => 'Server stopped';
  @override
  String subStopped(String server) => 'Control of $server has moved to another PC.';
  @override
  String headEnded(String server) => '$server is free again';
  @override
  String get subEnded => 'World saved to the hub.';
  @override
  String get subEndedNotUploaded =>
      'Last save kept on this PC: it is uploaded at the next session.';
  @override
  String headFailed(String server) => 'Unable to start $server';
  @override
  String get headConflict => 'Unsaved changes on this PC';
  @override
  String get subConflict => 'Choose what to keep before playing.';
  @override
  String sinceStarted(String duration, String time) => 'for $duration (started at $time)';
  @override
  String get stepsLabel => 'Session steps';
  @override
  String get stepSync => 'Update';
  @override
  String get stepStart => 'Start';
  @override
  String get stepPlay => 'Playing';
  @override
  String get stepSave => 'Saving';
  @override
  String get stepHub => 'Uploading';
  @override
  String get stepStop => 'Stop';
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
  String get onHub => 'On the hub';
  @override
  String uploadingValue(int percent) => 'uploading… $percent%';
  @override
  String get nothingYet => 'no saves yet';
  @override
  String get nextSave => 'Next save';
  @override
  String inTime(String mmss) => 'in $mmss';
  @override
  String get autostopTerm => 'Auto shutdown';
  @override
  String autostopValue(int minutes) => 'after $minutes min with no players';
  @override
  String get autostopOff => 'off';
  @override
  String uploadMeta(String done, String total, String speed) => '$done of $total, $speed/s';
  @override
  String timeLeft(String duration) => 'about $duration';
  @override
  String get uploadProgress => 'Uploading to the hub';
  @override
  String pillSyncingPercent(int percent) => 'Updating $percent%';
  @override
  String get downloadProgress => 'Downloading updates from the hub';
  @override
  String downloadFiles(int done, int total) => 'file $done of $total';
  @override
  String get lagTitle => 'Server overloaded';
  @override
  String lagText(double seconds) =>
      '${FormatStrings.of(Lang.en).decimal(seconds)} s behind: players may notice stutters. Close heavy programs or lower the '
      'view distance.';
  @override
  String get panelAddress => 'How to join';
  @override
  String get directIp => 'Direct IP';
  @override
  String copyAddress(String a) => 'Copy address $a';
  @override
  String get noAddress => 'Address of this PC not found. Check the network.';
  @override
  String get panelOnline => 'Online';
  @override
  String playersCount(int n, int? max) => max == null ? '$n' : '$n / $max';
  @override
  String since(String duration) => 'for $duration';
  @override
  String get nobodyYet => 'No players.';
  @override
  String avatarOf(String name) => '$name\'s avatar';
  @override
  String get panelServer => 'Server';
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
    'recovered' => '[MineSync] Pending local changes uploaded',
    _ => '[MineSync]',
  };
  @override
  String get panelNotices => 'Session notes';
  @override
  String noticeText(String code, List<String> paths, Strings common) => switch (code) {
    'keptMine' => 'The local changes are on the hub as a new version.',
    'unreadableKept' =>
      '${paths.length} files in use could not be read: previous version kept '
          '(${paths.firstOrNull ?? ''}).',
    'autostop' => 'No players for a while: server stopped after saving.',
    _ => common.playWarning(code),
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
  String get hubFullText =>
      'The game continues. Uploads resume when an admin frees space on the hub.';
  @override
  String get safeOnHub => 'Safe on the hub';
  @override
  String safeOnHubValue(String? time) =>
      time == null ? 'the last version before this session' : 'everything up to the save at $time';
  @override
  String get onlyHere => 'Only on this PC';
  @override
  String onlyHereValue(String folder) => 'later changes, in the folder $folder';
  @override
  String get whatToDo => 'What to do';
  @override
  String get lockLostTodo =>
      'do not restart. Contact whoever forced it: on the next start you can choose whether to '
      'keep or discard these changes.';
  @override
  String get details => 'Details';
  @override
  String get detailsLabel => 'Copy the details for an admin';
  @override
  String get hubLostTitle => 'Hub not reachable: the game continues';
  @override
  String get hubLostText =>
      'The game can continue. Saves stay on this PC and are uploaded when the hub is reachable '
      'again.';
  @override
  String get hubLostKeepOpen => 'If possible, keep MineSync open until the hub is reachable again.';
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
