// Texts of a server's page: header and the Overview, Players and Mods tabs.
// History and Administration have their own files (history_strings.dart,
// server_admin_strings.dart), reachable from here.
import 'package:ms_l10n/ms_l10n.dart';
import 'package:ms_protocol/ms_protocol.dart';

import 'history_strings.dart';
import 'server_admin_strings.dart';

export 'history_strings.dart';
export 'server_admin_strings.dart';

/// Distance from centimeters: km above a kilometer, otherwise meters.
String _distance(Lang l, int cm) => cm >= 100000
    ? '${FormatStrings.of(l).number(cm ~/ 100000)} km'
    : '${FormatStrings.of(l).number(cm ~/ 100)} m';

abstract final class ServerStrings {
  static ServerStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  /// History tab.
  HistoryStrings get history;

  /// Administration tab.
  ServerAdminStrings get admin;

  // header and tabs
  String get crumb;
  String tabsLabel(String server);
  String get tabOverview;
  String get tabPlayers;
  String get tabMods;
  String get tabHistory;
  String get tabAdmin;
  String get loadError;
  String get noMatch;

  // Overview: session and address
  String lastSession(String who, String start, String? end);

  // Overview: world and server
  String get worldTitle;
  String get fromLevel;
  String get noSaveYet;
  String get noLevel;
  String get worldName;
  String get worldVersion;
  String get difficulty;
  String difficultyName(Difficulty d);
  String hardcore(bool on);
  String get gameMode;
  String gameModeName(GameMode m);
  String get worldTime;
  String dayLine(String day, int? hours);
  String get spawn;
  String get seed;
  String get copySeed;
  String get propsTitle;
  String get fromProperties;
  String get noProperties;
  String get propsNote;
  String get motd;
  String get maxPlayers;
  String get pvp;
  String yesNo(bool v);
  String get whitelist;
  String onOff(bool v);
  String names(int n);
  String get viewDistance;
  String get simulationDistance;
  String chunks(int n);

  // Overview: statistics, recent history, space
  String get statsTitle;
  String get noSessions;
  String get playHours;
  String get hostHours;
  String get noRanking;
  String sessionsLabel(int n);
  String get average;
  String get longest;
  String get lastOne;
  String get ongoing;
  String keptNote(int n);
  String get recentTitle;
  String get recentLabel;
  String get allHistory;

  // Players
  String playersLead(int players, int online, int ops, String? at, {required bool whitelist});
  String get searchPlayer;
  String get sortBy;
  String get sortTime;
  String get sortDeaths;
  String get sortMobs;
  String get sortDistance;
  String get noPlayersTitle;
  String get noPlayersText;
  String get hostShort;
  String get op;
  String get outsideWhitelist;
  String get playTime;
  String playTimeValue(FormatStrings f, int ticks);
  String get deaths;
  String get mobKills;
  String get distance;
  String distanceValue(Lang l, int cm);

  // Mods
  String get searchMods;
  String get searchModsLabel;
  String get sortMods;
  String get filterMods;
  String get sortName;
  String get sortSize;
  String get sortRecent;
  String get modsListLabel;
  String get noMetaShort;
  String shownOf(int n, int total);
  String get noModsTitle;
  String get noModsText;
  String get closeDetail;
  String get authors;
  String get site;
  String openSite(String host);
  String get license;
  String get file;
  String get size;
  String get presentSince;
  String updatedIn(String gen);
  String sinceGen(String gen);
  String get modNote;
  String get noMetaTitle;
  String get noMetaText;

  String get zip;
  String freeText(String? address);
  String get nobodyOnline;
  String get emptyTitle;
  String get playingNow;
  String lastSeen(String when);
  String get whitelisted;
  String get viewMods;
  String get viewLabel;
  String get installed;
  String get filterAll;
  String get filterDisabled;
  String get filterBare;
  String filterChanged(String head);
  String get modsReadOnly;
}

final class _It implements ServerStrings {
  const _It();
  @override
  HistoryStrings get history => HistoryStrings.of(Lang.it);
  @override
  ServerAdminStrings get admin => ServerAdminStrings.of(Lang.it);
  @override
  String get crumb => 'Server';
  @override
  String tabsLabel(String server) => 'Sezioni del server $server';
  @override
  String get tabOverview => 'Panoramica';
  @override
  String get tabPlayers => 'Giocatori';
  @override
  String get tabMods => 'Mod';
  @override
  String get tabHistory => 'Storia';
  @override
  String get tabAdmin => 'Admin';
  @override
  String get loadError => 'Impossibile leggere questi dati';
  @override
  String get noMatch => 'Nessun risultato con questi filtri.';
  @override
  String lastSession(String who, String start, String? end) =>
      'Ultima sessione: $who, $start${end == null ? '' : ', fino alle $end'}';
  @override
  String get worldTitle => 'Mondo';
  @override
  String get fromLevel => 'da level.dat';
  @override
  String get noSaveYet => "I dati arrivano con il primo salvataggio dall'app.";
  @override
  String get noLevel => 'level.dat mancante o illeggibile in questa versione.';
  @override
  String get worldName => 'Nome';
  @override
  String get worldVersion => 'Versione';
  @override
  String get difficulty => 'Difficoltà';
  @override
  String difficultyName(Difficulty d) => switch (d) {
    Difficulty.peaceful => 'Pacifica',
    Difficulty.easy => 'Facile',
    Difficulty.normal => 'Normale',
    Difficulty.hard => 'Difficile',
  };
  @override
  String hardcore(bool on) => on ? 'hardcore sì' : 'hardcore no';
  @override
  String get gameMode => 'Modalità';
  @override
  String gameModeName(GameMode m) => switch (m) {
    GameMode.survival => 'Sopravvivenza',
    GameMode.creative => 'Creativa',
    GameMode.adventure => 'Avventura',
    GameMode.spectator => 'Spettatore',
  };
  @override
  String get worldTime => 'Tempo';
  @override
  String dayLine(String day, int? hours) =>
      hours == null ? 'giorno $day' : 'giorno $day, $hours h di mondo';
  @override
  String get spawn => 'Spawn';
  @override
  String get seed => 'Seed';
  @override
  String get copySeed => 'Copia seed';
  @override
  String get propsTitle => 'Server';
  @override
  String get fromProperties => 'da server.properties';
  @override
  String get noProperties => 'server.properties non presente in questa versione.';
  @override
  String get propsNote => "Si modificano nel file, dall'app o in gioco. Qui sono in sola lettura.";
  @override
  String get motd => 'Messaggio (motd)';
  @override
  String get maxPlayers => 'Max giocatori';
  @override
  String get pvp => 'PvP';
  @override
  String yesNo(bool v) => v ? 'Sì' : 'No';
  @override
  String get whitelist => 'Whitelist';
  @override
  String onOff(bool v) => v ? 'Attiva' : 'Spenta';
  @override
  String names(int n) => n == 1 ? '1 nome' : '$n nomi';
  @override
  String get viewDistance => 'Distanza di vista';
  @override
  String get simulationDistance => 'Distanza di simulazione';
  @override
  String chunks(int n) => '$n chunk';
  @override
  String get statsTitle => 'Statistiche';
  @override
  String get noSessions => 'Nessuna sessione di gioco. Le statistiche partono dalla prima.';
  @override
  String get playHours => 'Ore in gioco';
  @override
  String get hostHours => 'Ore di hosting';
  @override
  String get noRanking => 'Nessun dato disponibile.';
  @override
  String sessionsLabel(int n) => n == 1 ? 'Sessione' : 'Sessioni';
  @override
  String get average => 'Media';
  @override
  String get longest => 'La più lunga';
  @override
  String get lastOne => 'Ultima';
  @override
  String get ongoing => 'in corso';
  @override
  String keptNote(int n) => 'Conservate le ultime $n per server.';
  @override
  String get recentTitle => 'Storia recente';
  @override
  String get recentLabel => 'Ultime versioni';
  @override
  String get allHistory => 'Tutta la storia';
  @override
  String playersLead(int players, int online, int ops, String? at, {required bool whitelist}) =>
      '${players == 1 ? '1 giocatore' : '$players giocatori'}, $online online, $ops OP${whitelist ? ', whitelist attiva' : ''}. Statistiche dall\'ultimo salvataggio${at == null ? '' : ' ($at)'}.';
  @override
  String get searchPlayer => 'Cerca giocatore';
  @override
  String get sortBy => 'Ordina per';
  @override
  String get sortTime => 'Tempo';
  @override
  String get sortDeaths => 'Morti';
  @override
  String get sortMobs => 'Mob';
  @override
  String get sortDistance => 'Distanza';
  @override
  String get noPlayersTitle => 'Nessun giocatore';
  @override
  String get noPlayersText =>
      'I giocatori compaiono dopo la prima partita salvata sull\'hub. Nomi e statistiche provengono dai file del mondo.';
  @override
  String get hostShort => 'host';
  @override
  String get op => 'OP';
  @override
  String get outsideWhitelist => 'fuori whitelist';
  @override
  String get playTime => 'Tempo di gioco';
  @override
  String playTimeValue(FormatStrings f, int ticks) => f.duration(Duration(seconds: ticks ~/ 20));
  @override
  String get deaths => 'Morti';
  @override
  String get mobKills => 'Mob uccisi';
  @override
  String get distance => 'Distanza';
  @override
  String distanceValue(Lang l, int cm) => _distance(l, cm);
  @override
  String get searchMods => 'Cerca per nome, autore o file';
  @override
  String get searchModsLabel => 'Cerca mod';
  @override
  String get sortMods => 'Ordina';
  @override
  String get filterMods => 'Filtra le mod';
  @override
  String get sortName => 'Nome';
  @override
  String get sortSize => 'Dimensione';
  @override
  String get sortRecent => 'Aggiunte di recente';
  @override
  String get modsListLabel => 'Elenco mod';
  @override
  String get noMetaShort => 'nessun metadato';
  @override
  String shownOf(int n, int total) => '$n di $total';
  @override
  String get noModsTitle => 'Nessuna mod';
  @override
  String get noModsText => 'Nessun jar nella cartella mods/ dell\'ultima versione.';
  @override
  String get closeDetail => 'Chiudi il dettaglio';
  @override
  String get authors => 'Autori';
  @override
  String get site => 'Sito';
  @override
  String openSite(String host) => 'Apri $host in una nuova scheda';
  @override
  String get license => 'Licenza';
  @override
  String get file => 'File';
  @override
  String get size => 'Dimensione';
  @override
  String get presentSince => 'Presente da';
  @override
  String updatedIn(String gen) => 'aggiornata in $gen';
  @override
  String sinceGen(String gen) => 'da $gen';
  @override
  String get modNote =>
      'Dati letti dal file della mod. La mod serve anche sul PC di chi entra e l\'app la installa automaticamente.';
  @override
  String get noMetaTitle => 'Nessun metadato';
  @override
  String get noMetaText =>
      'Il jar non dichiara nome, versione né autori, come accade con mod fatte in casa o ricompilate. La mod funziona comunque.';
  @override
  String get zip => 'Scarica zip';
  @override
  String freeText(String? address) =>
      "Apri l'app e premi Gioca: scarica l'ultima versione e il tuo PC diventa l'host.${address == null ? '' : ' Gli altri giocatori entrano su $address.'}";
  @override
  String get nobodyOnline => 'Nessuno è ancora entrato.';
  @override
  String get emptyTitle => 'Vuoto';
  @override
  String get playingNow => 'in gioco ora';
  @override
  String lastSeen(String when) => 'visto $when';
  @override
  String get whitelisted => 'in whitelist';
  @override
  String get viewMods => 'Mod del server';
  @override
  String get viewLabel => 'Che cosa mostrare';
  @override
  String get installed => 'Installate';
  @override
  String get filterAll => 'Tutte';
  @override
  String get filterDisabled => 'Disattivate';
  @override
  String get filterBare => 'Senza metadati';
  @override
  String filterChanged(String head) => 'Cambiate in $head';
  @override
  String get modsReadOnly =>
      "Le mod si modificano dalla scheda Mod dell'app MineSync. Qui sono in sola lettura.";
}

final class _En implements ServerStrings {
  const _En();
  @override
  HistoryStrings get history => HistoryStrings.of(Lang.en);
  @override
  ServerAdminStrings get admin => ServerAdminStrings.of(Lang.en);
  @override
  String get crumb => 'Servers';
  @override
  String tabsLabel(String server) => 'Sections of server $server';
  @override
  String get tabOverview => 'Overview';
  @override
  String get tabPlayers => 'Players';
  @override
  String get tabMods => 'Mods';
  @override
  String get tabHistory => 'History';
  @override
  String get tabAdmin => 'Admin';
  @override
  String get loadError => 'Unable to read this data';
  @override
  String get noMatch => 'No results with these filters.';
  @override
  String lastSession(String who, String start, String? end) =>
      'Last session: $who, $start${end == null ? '' : ' to $end'}';
  @override
  String get worldTitle => 'World';
  @override
  String get fromLevel => 'from level.dat';
  @override
  String get noSaveYet => 'The data arrives with the first save from the app.';
  @override
  String get noLevel => 'level.dat is missing or unreadable in this version.';
  @override
  String get worldName => 'Name';
  @override
  String get worldVersion => 'Version';
  @override
  String get difficulty => 'Difficulty';
  @override
  String difficultyName(Difficulty d) => switch (d) {
    Difficulty.peaceful => 'Peaceful',
    Difficulty.easy => 'Easy',
    Difficulty.normal => 'Normal',
    Difficulty.hard => 'Hard',
  };
  @override
  String hardcore(bool on) => on ? 'hardcore yes' : 'hardcore no';
  @override
  String get gameMode => 'Game mode';
  @override
  String gameModeName(GameMode m) => switch (m) {
    GameMode.survival => 'Survival',
    GameMode.creative => 'Creative',
    GameMode.adventure => 'Adventure',
    GameMode.spectator => 'Spectator',
  };
  @override
  String get worldTime => 'Time';
  @override
  String dayLine(String day, int? hours) =>
      hours == null ? 'day $day' : 'day $day, $hours h of world time';
  @override
  String get spawn => 'Spawn';
  @override
  String get seed => 'Seed';
  @override
  String get copySeed => 'Copy seed';
  @override
  String get propsTitle => 'Server';
  @override
  String get fromProperties => 'from server.properties';
  @override
  String get noProperties => 'server.properties is not in this version.';
  @override
  String get propsNote => 'Changed in the file, from the app or in game. Read-only here.';
  @override
  String get motd => 'Message (motd)';
  @override
  String get maxPlayers => 'Max players';
  @override
  String get pvp => 'PvP';
  @override
  String yesNo(bool v) => v ? 'Yes' : 'No';
  @override
  String get whitelist => 'Whitelist';
  @override
  String onOff(bool v) => v ? 'On' : 'Off';
  @override
  String names(int n) => n == 1 ? '1 name' : '$n names';
  @override
  String get viewDistance => 'View distance';
  @override
  String get simulationDistance => 'Simulation distance';
  @override
  String chunks(int n) => n == 1 ? '1 chunk' : '$n chunks';
  @override
  String get statsTitle => 'Statistics';
  @override
  String get noSessions => 'No game sessions yet. Statistics start with the first one.';
  @override
  String get playHours => 'Hours in game';
  @override
  String get hostHours => 'Hosting hours';
  @override
  String get noRanking => 'No data yet.';
  @override
  String sessionsLabel(int n) => n == 1 ? 'Session' : 'Sessions';
  @override
  String get average => 'Average';
  @override
  String get longest => 'Longest';
  @override
  String get lastOne => 'Last';
  @override
  String get ongoing => 'ongoing';
  @override
  String keptNote(int n) => 'The last $n per server are kept.';
  @override
  String get recentTitle => 'Recent history';
  @override
  String get recentLabel => 'Latest versions';
  @override
  String get allHistory => 'All history';
  @override
  String playersLead(int players, int online, int ops, String? at, {required bool whitelist}) =>
      '${players == 1 ? '1 player' : '$players players'}, $online online, $ops OP${whitelist ? ', whitelist on' : ''}. Statistics from the last save${at == null ? '' : ' ($at)'}.';
  @override
  String get searchPlayer => 'Search player';
  @override
  String get sortBy => 'Sort by';
  @override
  String get sortTime => 'Time';
  @override
  String get sortDeaths => 'Deaths';
  @override
  String get sortMobs => 'Mobs';
  @override
  String get sortDistance => 'Distance';
  @override
  String get noPlayersTitle => 'No players yet';
  @override
  String get noPlayersText =>
      'Players appear after the first game saved to the hub. Names and statistics come from the world files.';
  @override
  String get hostShort => 'host';
  @override
  String get op => 'OP';
  @override
  String get outsideWhitelist => 'not whitelisted';
  @override
  String get playTime => 'Play time';
  @override
  String playTimeValue(FormatStrings f, int ticks) => f.duration(Duration(seconds: ticks ~/ 20));
  @override
  String get deaths => 'Deaths';
  @override
  String get mobKills => 'Mobs killed';
  @override
  String get distance => 'Distance';
  @override
  String distanceValue(Lang l, int cm) => _distance(l, cm);
  @override
  String get searchMods => 'Search by name, author or file';
  @override
  String get searchModsLabel => 'Search mods';
  @override
  String get sortMods => 'Sort';
  @override
  String get filterMods => 'Filter mods';
  @override
  String get sortName => 'Name';
  @override
  String get sortSize => 'Size';
  @override
  String get sortRecent => 'Recently added';
  @override
  String get modsListLabel => 'Mod list';
  @override
  String get noMetaShort => 'no metadata';
  @override
  String shownOf(int n, int total) => '$n of $total';
  @override
  String get noModsTitle => 'No mods';
  @override
  String get noModsText => 'No jars in the mods/ folder of the latest version.';
  @override
  String get closeDetail => 'Close the details';
  @override
  String get authors => 'Authors';
  @override
  String get site => 'Website';
  @override
  String openSite(String host) => 'Open $host in a new tab';
  @override
  String get license => 'Licence';
  @override
  String get file => 'File';
  @override
  String get size => 'Size';
  @override
  String get presentSince => 'Present since';
  @override
  String updatedIn(String gen) => 'updated in $gen';
  @override
  String sinceGen(String gen) => 'since $gen';
  @override
  String get modNote =>
      'Data read from the mod file. Players who join need it too, and the app installs it automatically.';
  @override
  String get noMetaTitle => 'No metadata';
  @override
  String get noMetaText =>
      'The jar declares no name, version or authors, as with home-made or rebuilt mods. The mod works anyway.';
  @override
  String get zip => 'Download zip';
  @override
  String freeText(String? address) =>
      'Open the app and press Play: it downloads the latest version and your PC becomes the host.${address == null ? '' : ' Other players join at $address.'}';
  @override
  String get nobodyOnline => 'Nobody has joined yet.';
  @override
  String get emptyTitle => 'Empty';
  @override
  String get playingNow => 'playing now';
  @override
  String lastSeen(String when) => 'last seen $when';
  @override
  String get whitelisted => 'whitelisted';
  @override
  String get viewMods => 'Server mods';
  @override
  String get viewLabel => 'What to show';
  @override
  String get installed => 'Installed';
  @override
  String get filterAll => 'All';
  @override
  String get filterDisabled => 'Disabled';
  @override
  String get filterBare => 'Without metadata';
  @override
  String filterChanged(String head) => 'Changed in $head';
  @override
  String get modsReadOnly =>
      'Mods are changed from the Mods tab of the MineSync app. Here they are read-only.';
}
