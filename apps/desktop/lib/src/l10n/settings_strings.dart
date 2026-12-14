// Testi delle impostazioni: preferenze dell'app su questo PC, preferenze
// per server, rete e informazioni sull'app.
import 'package:ms_l10n/ms_l10n.dart';

abstract final class SettingsStrings {
  static SettingsStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  String get title;
  String get intro;
  String get searchLabel;
  String get searchHint;
  String get sectionsLabel;
  String get autosaved;
  String get noMatch;

  // generali
  String get general;

  /// Sezioni dell'indice (una pagina ciascuna).
  String get sectionHub;
  String get sectionLook;
  String get sectionStartup;
  String get sectionNotifications;

  /// Riga della pagina Hub (il titolo del pannello dice già «Hub»).
  String get hubConnection;

  // sezione Server e sottotitoli delle sezioni (in testa alla pagina)
  String get sectionServers;
  String get subHub;
  String get subServers;
  String get subLook;
  String get subStartup;
  String get subNotifications;
  String get subNetwork;
  String get subInfo;
  String get searchTitle;
  String searchSub(String q);

  // impostazioni nuove
  String get worldsDir;
  String get worldsDirHint;
  String get defaultMemory;
  String get defaultMemoryHint;
  String get quietInGame;
  String get quietInGameHint;
  String get prefetch;
  String get prefetchHint;
  String get hub;
  String hubHint(String? address, String name, bool admin);
  String notConnectedTo(String address);
  String get notConnected;
  String get changeHub;
  String get language;
  String get italian;
  String get english;
  String get asSystem;
  String get theme;
  String get dark;
  String get light;
  String get style;
  // nulli: il titolo basta
  String get styleHint;
  String get prato;
  String get abisso;
  String get size;
  String get sizeHint;
  String get sizeNormal;
  String get sizeLarge;
  String get sizeLarger;
  String get motion;
  String get motionHint;
  String get autostart;
  String get autostartHint;
  String get tray;
  String get trayHint;
  String get notifications;
  String get notificationsHint;
  String get notifyFriendOpens;
  String get notifyServerFree;
  String get notifySessionProblems;
  String get notifyEverySave;
  String get notifyUpdate;

  // spiegazioni: ogni riga delle impostazioni ha titolo e sottotitolo
  String get languageHint;
  String get themeHint;
  String get notifyFriendOpensHint;
  String get notifyServerFreeHint;
  String get notifySessionProblemsHint;
  String get notifyEverySaveHint;
  String get notifyUpdateHint;
  String get bwPercentHint;
  String get kibHint;

  // per server
  String get noServers;
  String get folder;
  String folderHint(String server);
  String get java;
  String javaHint(String? what, int? major);
  String get javaAuto;
  String get recommended;
  String get javaOk;
  String get javaSearching;
  String get memory;
  String get memoryHint;
  String get memorySet;
  String get memoryMax;
  String gb(int g);
  String get autostop;
  String autostopHint(int minutes);

  // rete
  String get network;
  String get bandwidth;
  String get bandwidthHint;
  String get bandwidthLabel;
  String get bwAuto;
  String bwAutoMeta(String? measured);
  String get bwPercent;
  String bwPercentMeta(int percent);
  String get bwFixed;
  String bwFixedMeta(int kib);
  String get kibLabel;
  String get kibUnit;
  String get bwNone;
  String get bwNoneMeta;

  // info
  String get info;
  String platform(String os);
  String ready(String version);
  String get restartUpdate;
  String get updates;
  String get updatesHint;
  String get checkNow;
  String get upToDate;
  String get diagnostics;
  String get diagnosticsHint;
  String get copyDiagnostics;
  String get copied;
  String get logs;
  String get logsHint;
  String get openLogs;
  String get exportBundle;
  String exported(String path);
  String get exportFailed;
}

final class _It implements SettingsStrings {
  const _It();
  @override
  String get title => 'Impostazioni';
  @override
  String get intro =>
      'Valide solo per questo PC. Le regole comuni (salvataggi, spazio) sono nell\'Admin '
      'dell\'hub.';
  @override
  String get searchLabel => 'Cerca nelle impostazioni';
  @override
  String get searchHint => 'Cerca';
  @override
  String get sectionsLabel => 'Sezioni delle impostazioni';
  @override
  String get autosaved => '';
  @override
  String get noMatch => 'Nessuna impostazione corrisponde alla ricerca.';
  @override
  String get general => 'Generali';
  @override
  String get sectionHub => 'Hub';
  @override
  String get sectionLook => 'Aspetto';
  @override
  String get sectionStartup => 'Avvio e finestra';
  @override
  String get sectionNotifications => 'Notifiche';
  @override
  String get hubConnection => 'Connessione';
  @override
  String get sectionServers => 'Server';
  @override
  String get subHub => 'L\'hub a cui è collegato questo PC.';
  @override
  String get subServers => 'Dove vanno i server su questo PC e con quanta memoria partono.';
  @override
  String get subLook => 'Lingua, colori e dimensione dell\'interfaccia.';
  @override
  String get subStartup => 'Come parte MineSync e cosa fa quando chiudi la finestra.';
  @override
  String get subNotifications => 'Quali avvisi mostrare sul desktop e quando.';
  @override
  String get subNetwork => 'Quanta connessione usano i salvataggi e i download in anticipo.';
  @override
  String get subInfo => 'Versione, aggiornamenti e diagnostica.';
  @override
  String get searchTitle => 'Risultati della ricerca';
  @override
  String searchSub(String q) => 'Le impostazioni che contengono «$q».';
  @override
  String get worldsDir => 'Cartella dei mondi';
  @override
  String get worldsDirHint =>
      'Dove si creano le cartelle dei server nuovi. Quelli già collegati restano dove sono.';
  @override
  String get defaultMemory => 'Memoria predefinita';
  @override
  String get defaultMemoryHint =>
      'La memoria con cui parte un server nuovo; ogni server la cambia nella sua pagina.';
  @override
  String get quietInGame => 'Non disturbare in gioco';
  @override
  String get quietInGameHint =>
      'Mentre ospiti, solo i problemi della sessione mostrano una notifica.';
  @override
  String get prefetch => 'Scarica in anticipo';
  @override
  String get prefetchHint =>
      'Gli aggiornamenti dei server collegati arrivano in background, così Gioca parte subito.';
  @override
  String get hub => 'Hub';
  @override
  String hubHint(String? address, String name, bool admin) =>
      'Connesso${address == null ? '' : ' a $address'} come $name${admin ? ' (admin)' : ''}.';
  @override
  String notConnectedTo(String address) => 'Non connesso a $address.';
  @override
  String get notConnected => 'Non connesso.';
  @override
  String get changeHub => 'Cambia hub…';
  @override
  String get language => 'Lingua';
  @override
  String get italian => 'Italiano';
  @override
  String get english => 'English';
  @override
  String get asSystem => 'Come il sistema';
  @override
  String get theme => 'Tema';
  @override
  String get dark => 'Scuro';
  @override
  String get light => 'Chiaro';
  @override
  String get style => 'Stile';
  @override
  String get styleHint => 'I colori dell\'app: Prato verde, Abisso viola.';
  @override
  String get prato => 'Prato';
  @override
  String get abisso => 'Abisso';
  @override
  String get size => 'Dimensione dell\'interfaccia';
  @override
  String get sizeHint => 'Ingrandisce l\'interfaccia a passi interi, per mantenere la nitidezza.';
  @override
  String get sizeNormal => 'Normale';
  @override
  String get sizeLarge => 'Grande';
  @override
  String get sizeLarger => 'Più grande';
  @override
  String get motion => 'Meno animazioni';
  @override
  String get motionHint => 'Disattiva lampeggi e movimenti.';
  @override
  String get autostart => 'Avvia con il computer';
  @override
  String get autostartHint => 'MineSync si avvia nascosto e scarica in anticipo gli aggiornamenti.';
  @override
  String get tray => 'Tieni MineSync in background quando chiudi la finestra';
  @override
  String get trayHint => 'Un server in esecuzione resta attivo.';
  @override
  String get notifications => 'Notifiche sul desktop';
  @override
  String get notificationsHint => 'Gli avvisi che MineSync mostra sul desktop.';
  @override
  String get notifyFriendOpens => 'Un giocatore avvia un server';
  @override
  String get notifyServerFree => 'Un server atteso torna libero';
  @override
  String get notifySessionProblems => 'Problemi durante la sessione';
  @override
  String get notifyEverySave => 'Ogni salvataggio sull\'hub';
  @override
  String get notifyUpdate => 'Aggiornamento di MineSync pronto';
  @override
  String get languageHint => 'La lingua dell\'app. «Come il sistema» segue quella del PC.';
  @override
  String get themeHint => 'Colori chiari o scuri. «Come il sistema» segue il PC.';
  @override
  String get notifyFriendOpensHint => 'Quando qualcuno avvia un server di questo hub.';
  @override
  String get notifyServerFreeHint => 'Quando si libera un server per cui hai chiesto l\'avviso.';
  @override
  String get notifySessionProblemsHint => 'Crash del server o hub non raggiungibile mentre ospiti.';
  @override
  String get notifyEverySaveHint => 'Ogni salvataggio caricato sull\'hub mentre ospiti.';
  @override
  String get notifyUpdateHint => 'Una versione nuova è scaricata e si installa al riavvio.';
  @override
  String get bwPercentHint => 'La parte della velocità misurata usata per i caricamenti.';
  @override
  String get kibHint => 'La velocità massima dei caricamenti durante il gioco.';
  @override
  String get noServers => 'Nessun server sull\'hub.';
  @override
  String get folder => 'Cartella su questo PC';
  @override
  String folderHint(String server) => 'Posizione della copia locale di $server.';
  @override
  String get java => 'Java';
  @override
  String javaHint(String? what, int? major) => major == null
      ? 'Versione scelta automaticamente in base al server.'
      : '${what ?? 'Il server'} richiede Java $major.';
  @override
  String get javaAuto => 'Automatico';
  @override
  String get recommended => 'consigliato';
  @override
  String get javaOk => 'va bene';
  @override
  String get javaSearching => 'Ricerca…';
  @override
  String get memory => 'Memoria per il server';
  @override
  String get memoryHint => 'Facoltativa. Se disattivata, si usa quella indicata dallo script.';
  @override
  String get memorySet => 'Imposta la memoria manualmente';
  @override
  String get memoryMax => 'Memoria massima';
  @override
  String gb(int g) => '$g GB';
  @override
  String get autostop => 'Arresto automatico senza giocatori';
  @override
  String autostopHint(int minutes) => 'Dopo $minutes min senza giocatori, con salvataggio.';
  @override
  String get network => 'Rete';
  @override
  String get bandwidth => 'Limite di banda per i caricamenti';
  @override
  String get bandwidthHint =>
      'Durante il gioco i salvataggi vengono caricati sull\'hub senza saturare la connessione.';
  @override
  String get bandwidthLabel => 'Limite di banda';
  @override
  String get bwAuto => 'Automatico';
  @override
  String bwAutoMeta(String? measured) => measured == null
      ? '70% della velocità misurata (la misura avviene al primo caricamento)'
      : '70% della velocità misurata, ora circa $measured/s';
  @override
  String get bwPercent => 'Percentuale';
  @override
  String bwPercentMeta(int percent) => '$percent% della velocità misurata';
  @override
  String get bwFixed => 'Velocità fissa';
  @override
  String bwFixedMeta(int kib) => '$kib KB/s, sempre la stessa';
  @override
  String get kibLabel => 'KB al secondo';
  @override
  String get kibUnit => 'KB/s';
  @override
  String get bwNone => 'Nessun limite';
  @override
  String get bwNoneMeta => 'il più veloce possibile';
  @override
  String get info => 'Info';
  @override
  String platform(String os) => os;
  @override
  String ready(String version) => '$version pronto';
  @override
  String get restartUpdate => 'Riavvia e aggiorna';
  @override
  String get updates => 'Aggiornamenti automatici';
  @override
  String get updatesHint => 'Mai durante il gioco.';
  @override
  String get checkNow => 'Controlla ora';
  @override
  String get upToDate => 'aggiornato';
  @override
  String get diagnostics => 'Diagnostica';
  @override
  String get diagnosticsHint => 'Copia le informazioni tecniche e inviale a chi gestisce l\'hub.';
  @override
  String get copyDiagnostics => 'Copia info diagnostiche';
  @override
  String get copied => 'Copiato negli appunti';
  @override
  String get logs => 'Log';
  @override
  String get logsHint =>
      'L\'app registra cosa fa e gli errori. Il pacchetto .zip contiene i log e le informazioni tecniche, senza token né il percorso della tua cartella personale.';
  @override
  String get openLogs => 'Apri cartella';
  @override
  String get exportBundle => 'Esporta pacchetto';
  @override
  String exported(String path) => 'Pacchetto salvato in $path';
  @override
  String get exportFailed => 'Esportazione non riuscita';
}

final class _En implements SettingsStrings {
  const _En();
  @override
  String get title => 'Settings';
  @override
  String get intro => 'Apply to this PC only. Shared rules (saves, space) are in the hub\'s Admin.';
  @override
  String get searchLabel => 'Search the settings';
  @override
  String get searchHint => 'Search';
  @override
  String get sectionsLabel => 'Settings sections';
  @override
  String get autosaved => '';
  @override
  String get noMatch => 'No setting matches the search.';
  @override
  String get general => 'General';
  @override
  String get sectionHub => 'Hub';
  @override
  String get sectionLook => 'Appearance';
  @override
  String get sectionStartup => 'Startup and window';
  @override
  String get sectionNotifications => 'Notifications';
  @override
  String get hubConnection => 'Connection';
  @override
  String get sectionServers => 'Servers';
  @override
  String get subHub => 'The hub this PC is connected to.';
  @override
  String get subServers => 'Where servers go on this PC and how much memory they start with.';
  @override
  String get subLook => 'Language, colours and size of the interface.';
  @override
  String get subStartup => 'How MineSync starts and what it does when you close the window.';
  @override
  String get subNotifications => 'Which alerts to show on the desktop, and when.';
  @override
  String get subNetwork => 'How much of the connection saves and early downloads use.';
  @override
  String get subInfo => 'Version, updates and diagnostics.';
  @override
  String get searchTitle => 'Search results';
  @override
  String searchSub(String q) => 'The settings that contain «$q».';
  @override
  String get worldsDir => 'Worlds folder';
  @override
  String get worldsDirHint =>
      'Where the folders of new servers are created. Servers already linked stay where they are.';
  @override
  String get defaultMemory => 'Default memory';
  @override
  String get defaultMemoryHint =>
      'The memory a new server starts with; each server changes it on its own page.';
  @override
  String get quietInGame => 'Do not disturb while playing';
  @override
  String get quietInGameHint => 'While you host, only session problems show a notification.';
  @override
  String get prefetch => 'Download in advance';
  @override
  String get prefetchHint =>
      'Updates of linked servers arrive in the background, so Play starts at once.';
  @override
  String get hub => 'Hub';
  @override
  String hubHint(String? address, String name, bool admin) =>
      'Connected${address == null ? '' : ' to $address'} as $name${admin ? ' (admin)' : ''}.';
  @override
  String notConnectedTo(String address) => 'Not connected to $address.';
  @override
  String get notConnected => 'Not connected.';
  @override
  String get changeHub => 'Change hub…';
  @override
  String get language => 'Language';
  @override
  String get italian => 'Italiano';
  @override
  String get english => 'English';
  @override
  String get asSystem => 'Same as the system';
  @override
  String get theme => 'Theme';
  @override
  String get dark => 'Dark';
  @override
  String get light => 'Light';
  @override
  String get style => 'Style';
  @override
  String get styleHint => 'The colours of the app: green Prato, violet Abisso.';
  @override
  String get prato => 'Prato';
  @override
  String get abisso => 'Abisso';
  @override
  String get size => 'Interface size';
  @override
  String get sizeHint => 'Scales the interface in whole steps to keep it sharp.';
  @override
  String get sizeNormal => 'Normal';
  @override
  String get sizeLarge => 'Large';
  @override
  String get sizeLarger => 'Larger';
  @override
  String get motion => 'Less motion';
  @override
  String get motionHint => 'Turns off blinking and movement.';
  @override
  String get autostart => 'Start with the computer';
  @override
  String get autostartHint => 'MineSync starts hidden and downloads updates in advance.';
  @override
  String get tray => 'Keep running in the background when the window is closed';
  @override
  String get trayHint => 'A running server keeps running.';
  @override
  String get notifications => 'Desktop notifications';
  @override
  String get notificationsHint => 'The alerts MineSync shows on the desktop.';
  @override
  String get notifyFriendOpens => 'A player starts a server';
  @override
  String get notifyServerFree => 'An awaited server is free';
  @override
  String get notifySessionProblems => 'Problems during the session';
  @override
  String get notifyEverySave => 'Every save on the hub';
  @override
  String get notifyUpdate => 'MineSync update ready';
  @override
  String get languageHint => 'The language of the app. «Same as the system» follows the PC.';
  @override
  String get themeHint => 'Light or dark colours. «Same as the system» follows the PC.';
  @override
  String get notifyFriendOpensHint => 'When someone starts a server of this hub.';
  @override
  String get notifyServerFreeHint => 'When a server you asked to be told about becomes free.';
  @override
  String get notifySessionProblemsHint => 'A server crash or an unreachable hub while you host.';
  @override
  String get notifyEverySaveHint => 'Every save uploaded to the hub while you host.';
  @override
  String get notifyUpdateHint => 'A new version is downloaded and installs at the next restart.';
  @override
  String get bwPercentHint => 'The share of the measured speed used for uploads.';
  @override
  String get kibHint => 'The highest upload speed while playing.';
  @override
  String get noServers => 'No servers on the hub.';
  @override
  String get folder => 'Folder on this PC';
  @override
  String folderHint(String server) => 'Location of the local copy of $server.';
  @override
  String get java => 'Java';
  @override
  String javaHint(String? what, int? major) => major == null
      ? 'Version chosen automatically for the server.'
      : '${what ?? 'The server'} requires Java $major.';
  @override
  String get javaAuto => 'Automatic';
  @override
  String get recommended => 'recommended';
  @override
  String get javaOk => 'fine';
  @override
  String get javaSearching => 'Searching…';
  @override
  String get memory => 'Server memory';
  @override
  String get memoryHint => 'Optional. When off, the script\'s value is used.';
  @override
  String get memorySet => 'Set memory manually';
  @override
  String get memoryMax => 'Maximum memory';
  @override
  String gb(int g) => '$g GB';
  @override
  String get autostop => 'Stop automatically when empty';
  @override
  String autostopHint(int minutes) => 'After $minutes min with no players, after saving.';
  @override
  String get network => 'Network';
  @override
  String get bandwidth => 'Upload bandwidth limit';
  @override
  String get bandwidthHint =>
      'Saves are uploaded to the hub during play without saturating the connection.';
  @override
  String get bandwidthLabel => 'Bandwidth limit';
  @override
  String get bwAuto => 'Automatic';
  @override
  String bwAutoMeta(String? measured) => measured == null
      ? '70% of the measured speed (measured on the first upload)'
      : '70% of the measured speed, currently about $measured/s';
  @override
  String get bwPercent => 'Percentage';
  @override
  String bwPercentMeta(int percent) => '$percent% of the measured speed';
  @override
  String get bwFixed => 'Fixed speed';
  @override
  String bwFixedMeta(int kib) => '$kib KB/s, always the same';
  @override
  String get kibLabel => 'KB per second';
  @override
  String get kibUnit => 'KB/s';
  @override
  String get bwNone => 'No limit';
  @override
  String get bwNoneMeta => 'as fast as possible';
  @override
  String get info => 'About';
  @override
  String platform(String os) => os;
  @override
  String ready(String version) => '$version ready';
  @override
  String get restartUpdate => 'Restart and update';
  @override
  String get updates => 'Automatic updates';
  @override
  String get updatesHint => 'Never while playing.';
  @override
  String get checkNow => 'Check now';
  @override
  String get upToDate => 'up to date';
  @override
  String get diagnostics => 'Diagnostics';
  @override
  String get diagnosticsHint => 'Copy the technical details and send them to whoever runs the hub.';
  @override
  String get copyDiagnostics => 'Copy diagnostic info';
  @override
  String get copied => 'Copied to the clipboard';
  @override
  String get logs => 'Logs';
  @override
  String get logsHint =>
      'The app records what it does and its errors. The .zip package holds the logs and technical details, without tokens or the path of your home folder.';
  @override
  String get openLogs => 'Open folder';
  @override
  String get exportBundle => 'Export package';
  @override
  String exported(String path) => 'Package saved in $path';
  @override
  String get exportFailed => 'Export failed';
}
