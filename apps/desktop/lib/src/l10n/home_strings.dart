// Home texts that only the app has: notices, what a server offers, empty state,
// download in the background, cleanup.
import 'package:ms_l10n/ms_l10n.dart';

abstract final class HomeStrings {
  static HomeStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  /// [full] when saves are refused already, not only soon.
  String hubFullTitle(String free, String total, {required bool full});
  String hubFullText({required bool full});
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

  String get whatToDo;
  String get prefetch;
  String prefetching(String server);
  String get youHostElsewhere;
  String get openSession;

  String get emptyTitle;
  String get emptyText;
  String get createFirst;
  String get notAdminHint;

  String get noServers;

  String get nsMinecraftHint;
  String get nsGenericHint;
}

final class _It implements HomeStrings {
  const _It();
  @override
  String hubFullTitle(String free, String total, {required bool full}) =>
      'Disco dell\'hub ${full ? '' : 'quasi '}pieno: liberi $free su $total';
  @override
  String hubFullText({required bool full}) =>
      'I mondi salvati finora sono al sicuro. '
      '${full ? 'I nuovi salvataggi' : 'Se lo spazio finisce, i salvataggi successivi'} vengono '
      'rifiutati e il mondo resta solo sul PC di chi gioca. Un admin può eliminare le versioni '
      'vecchie.';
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
  String get whatToDo => 'Cosa fare';
  @override
  String get prefetch => 'Download degli aggiornamenti';
  @override
  String prefetching(String server) =>
      'Scarico in anticipo $server. Il server parte subito quando premi Gioca.';
  @override
  String get youHostElsewhere => 'Avviato a tuo nome, non in questa finestra.';
  @override
  String get openSession => 'Apri la sessione';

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
  String get noServers => 'Nessun server.';

  @override
  String get nsMinecraftHint => 'Minecraft: mondo, mod e Java riconosciuti automaticamente.';
  @override
  String get nsGenericHint => 'Cartella generica: i file vengono sincronizzati così come sono.';
}

final class _En implements HomeStrings {
  const _En();
  @override
  String hubFullTitle(String free, String total, {required bool full}) =>
      'Hub disk ${full ? '' : 'nearly '}full: $free free of $total';
  @override
  String hubFullText({required bool full}) =>
      'The worlds saved so far are safe. '
      '${full ? 'New saves' : 'If space runs out, further saves'} are refused and the world stays '
      'only on the host\'s PC. An admin can clean up old versions.';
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
  String get whatToDo => 'What to do';
  @override
  String get prefetch => 'Downloading updates';
  @override
  String prefetching(String server) =>
      'Pre-loading $server. The server starts at once when you press Play.';
  @override
  String get youHostElsewhere => 'Started under your name, not in this window.';
  @override
  String get openSession => 'Open the session';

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
  String get noServers => 'No servers.';

  @override
  String get nsMinecraftHint => 'Minecraft: world, mods and Java detected automatically.';
  @override
  String get nsGenericHint => 'Generic folder: files are synced as they are.';
}
