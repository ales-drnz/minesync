// Home texts: notices, server cards, activity, connection, this PC, empty
// state, prefetch in the sidebar and the «New server» dialog.
import 'package:ms_l10n/ms_l10n.dart';

abstract final class HomeStrings {
  static HomeStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  String get offlineTitle;
  String offlineText(int retrySeconds);
  String hubFullTitle(String free, String total);
  String get hubFullText;
  String get cleanup;

  String get gcTitle;
  String get gcText;
  String gcKeepN(int n);
  String get gcVersions;
  String gcVersionsValue(int now, int after);
  String get gcLoading;
  String updateTitle(String version);
  String get updateText;
  String get later;
  String get restartNow;

  String get question;
  String get stillEmpty;
  String playingOnline(int online);
  String playingSince(String since);
  String freeMeta(String who, String when);
  String get freeNever;
  String staleMeta(String duration);
  String get addressPending;
  String get whatToDo;
  String get prefetch;
  String get youHost;
  String get youHostElsewhere;
  String get openSession;

  String get activity;
  String get showAll;
  String get showLess;
  String get olderActivity;
  String get olderFailed;
  String get noActivity;

  String get emptyTitle;
  String get emptyText;
  String get createFirst;
  String get notAdminHint;
  String connectedTo(String hub, int ms);

  String get noServers;
  String get prefetchWord;
  String get prefetchHint;

  String get nsMinecraftHint;
  String get nsGenericHint;
}

final class _It implements HomeStrings {
  const _It();
  @override
  String get offlineTitle => 'Offline: hub non raggiungibile';
  @override
  String offlineText(int retrySeconds) =>
      'I mondi su questo PC sono al sicuro. Per giocare serve l\'hub: controlla che ZeroTier sia '
      'attivo. Nuovo tentativo tra $retrySeconds s.';
  @override
  String hubFullTitle(String free, String total) =>
      'Disco dell\'hub quasi pieno: liberi $free su $total';
  @override
  String get hubFullText =>
      'I mondi salvati finora sono al sicuro. Se lo spazio finisce, i salvataggi successivi '
      'vengono rifiutati e il mondo resta solo sul PC di chi gioca. Un admin può eliminare le '
      'versioni vecchie.';
  @override
  String get cleanup => 'Pulizia…';

  @override
  String get gcTitle => 'Pulizia delle versioni vecchie';
  @override
  String get gcText =>
      'Le versioni più recenti di ogni server restano, quelle più vecchie vengono eliminate '
      'dall\'hub. Lo stato attuale dei mondi non cambia.';
  @override
  String gcKeepN(int n) => 'ultime $n';
  @override
  String get gcVersions => 'Versioni sull\'hub';
  @override
  String gcVersionsValue(int now, int after) => 'da $now a $after';
  @override
  String get gcLoading => 'Calcolo delle versioni eliminabili…';
  @override
  String updateTitle(String version) => 'MineSync $version è pronto';
  @override
  String get updateText =>
      'Scaricato e verificato. Il riavvio richiede pochi secondi e non avviene mai mentre ospiti '
      'un server.';
  @override
  String get later => 'Più tardi';
  @override
  String get restartNow => 'Riavvia ora';

  @override
  String get question => 'Scegli un server';
  @override
  String get stillEmpty => 'ancora vuoto';
  @override
  String playingOnline(int online) => '$online online';
  @override
  String playingSince(String since) => 'da $since';
  @override
  String freeMeta(String who, String when) => '$who ha giocato $when';
  @override
  String get freeNever => 'nessuno ha ancora giocato';
  @override
  String staleMeta(String duration) => 'non risponde da $duration';
  @override
  String get addressPending => 'l\'indirizzo compare quando il server è pronto';
  @override
  String get whatToDo => 'Cosa fare';
  @override
  String get prefetch => 'Download degli aggiornamenti';
  @override
  String get youHost => 'Ospitato da questo PC.';
  @override
  String get youHostElsewhere => 'Avviato a tuo nome, non in questa finestra.';
  @override
  String get openSession => 'Apri la sessione';

  @override
  String get activity => 'Attività';
  @override
  String get showAll => 'Tutta l\'attività';
  @override
  String get showLess => 'Meno attività';
  @override
  String get olderActivity => 'Più vecchie';
  @override
  String get olderFailed => 'Impossibile leggere l\'attività più vecchia.';
  @override
  String get noActivity => 'Nessuna attività.';

  @override
  String get emptyTitle => 'Ancora nessun server';
  @override
  String get emptyText =>
      'Un server è un mondo condiviso: chi gioca lo ospita sul suo PC, gli altri entrano. A fine '
      'sessione il mondo si salva sull\'hub per il giocatore successivo.';
  @override
  String get createFirst => 'Crea il primo server';
  @override
  String get notAdminHint =>
      'Se non sei admin, chiedi a chi gestisce l\'hub di crearne uno: comparirà qui '
      'automaticamente.';
  @override
  String connectedTo(String hub, int ms) => 'Connesso a $hub ($ms ms)';

  @override
  String get noServers => 'Nessun server.';
  @override
  String get prefetchWord => 'Pre-scarico';
  @override
  String get prefetchHint => 'Il server parte subito quando premi Gioca.';

  @override
  String get nsMinecraftHint => 'Minecraft: mondo, mod e Java riconosciuti automaticamente.';
  @override
  String get nsGenericHint => 'Cartella generica: i file vengono sincronizzati così come sono.';
}

final class _En implements HomeStrings {
  const _En();
  @override
  String get offlineTitle => 'Offline: hub unreachable';
  @override
  String offlineText(int retrySeconds) =>
      'The worlds on this PC are safe. Playing requires the hub: check that ZeroTier is running. '
      'Retrying in $retrySeconds s.';
  @override
  String hubFullTitle(String free, String total) => 'Hub disk nearly full: $free free of $total';
  @override
  String get hubFullText =>
      'The worlds saved so far are safe. If space runs out, further saves are refused and the '
      'world stays only on the host\'s PC. An admin can clean up old versions.';
  @override
  String get cleanup => 'Clean up…';

  @override
  String get gcTitle => 'Clean up old versions';
  @override
  String get gcText =>
      'The most recent versions of every server are kept and older ones are deleted from the '
      'hub. The current state of the worlds is not affected.';
  @override
  String gcKeepN(int n) => 'last $n';
  @override
  String get gcVersions => 'Versions on the hub';
  @override
  String gcVersionsValue(int now, int after) => 'from $now to $after';
  @override
  String get gcLoading => 'Calculating what can be removed…';
  @override
  String updateTitle(String version) => 'MineSync $version is ready';
  @override
  String get updateText =>
      'Downloaded and verified. Restarting takes a few seconds and never happens while you host '
      'a server.';
  @override
  String get later => 'Later';
  @override
  String get restartNow => 'Restart now';

  @override
  String get question => 'Choose a server';
  @override
  String get stillEmpty => 'still empty';
  @override
  String playingOnline(int online) => '$online online';
  @override
  String playingSince(String since) => 'for $since';
  @override
  String freeMeta(String who, String when) => '$who played $when';
  @override
  String get freeNever => 'nobody has played yet';
  @override
  String staleMeta(String duration) => 'not responding for $duration';
  @override
  String get addressPending => 'the address appears when the server is ready';
  @override
  String get whatToDo => 'What to do';
  @override
  String get prefetch => 'Downloading updates';
  @override
  String get youHost => 'Hosted from this PC.';
  @override
  String get youHostElsewhere => 'Started under your name, not in this window.';
  @override
  String get openSession => 'Open the session';

  @override
  String get activity => 'Activity';
  @override
  String get showAll => 'All activity';
  @override
  String get showLess => 'Less activity';
  @override
  String get olderActivity => 'Older';
  @override
  String get olderFailed => 'Unable to read older activity.';
  @override
  String get noActivity => 'No activity yet.';

  @override
  String get emptyTitle => 'No servers yet';
  @override
  String get emptyText =>
      'A server is a shared world: the player hosts it on their PC, the others join. At the end '
      'of the session, the world is saved to the hub for the next player.';
  @override
  String get createFirst => 'Create the first server';
  @override
  String get notAdminHint =>
      'If you are not an admin, ask the hub admin to create one: it will appear here '
      'automatically.';
  @override
  String connectedTo(String hub, int ms) => 'Connected to $hub ($ms ms)';

  @override
  String get noServers => 'No servers.';
  @override
  String get prefetchWord => 'Pre-loading';
  @override
  String get prefetchHint => 'The server starts at once when you press Play.';

  @override
  String get nsMinecraftHint => 'Minecraft: world, mods and Java detected automatically.';
  @override
  String get nsGenericHint => 'Generic folder: files are synced as they are.';
}
