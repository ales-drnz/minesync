// Words for the state of a server: free, being played, only being uploaded to,
// not responding. A null name is whoever is looking.
import 'format.dart';
import 'lang.dart';

abstract final class LockStrings {
  static LockStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  // --- the word of the badge ---
  String get free;
  String get playing;

  /// The lock is held only to upload from the app: nobody is playing.
  String get uploading;
  String get stale;

  /// Whoever is looking, in a list of names.
  String get you;

  // --- the line beside the badge ---
  /// Who played last and when; nobody yet without [who].
  String freeLine(String? who, String? when);
  Rich playingLine(String? who, String since, int online);
  Rich uploadingLine(String? who, String since);

  /// [since] is how long ago the last signal came, null if never.
  Rich staleLine(String? who, String? since);

  /// After the facts of a server without a version.
  String get stillEmpty;

  /// In place of the address of a server that is starting.
  String get addressPending;

  // --- as a sentence ---
  String get freeTitle;
  String playingTitle(String? who);
  String uploadingTitle(String? who);
  String staleTitle(String? who);

  /// [saved] is how long ago the last save was (`FormatStrings.ago`).
  String playingText(String since, int online, {String? saved});
  String uploadingText(String since);

  /// [at] is when the last signal came (`FormatStrings.clockOn`), [ago] how
  /// long ago, if it was today.
  String staleText(String? at, {String? ago});

  /// Who saved last and how long ago.
  String lastSave(String who, String ago);

  // --- where the world is, while a server does not respond ---
  String get worldWhere;
  String get safeOnHub;
  String safeUpTo(String who, String at);
  String maybeOnly(String who);
  String maybeAfter(String at);

  /// [force] where the reader can take the server, false where it can only be
  /// released.
  String waitAdvice(String who, {required bool force});
}

final class _It implements LockStrings {
  const _It();
  @override
  String get free => 'Libero';
  @override
  String get playing => 'In gioco';
  @override
  String get uploading => 'Caricamento';
  @override
  String get stale => 'Non risponde';
  @override
  String get you => 'tu';

  @override
  String freeLine(String? who, String? when) =>
      who == null ? 'nessuno ha ancora giocato' : '$who ha giocato${when == null ? '' : ' $when'}';
  @override
  Rich playingLine(String? who, String since, int online) => [
    (who ?? 'Tu', true),
    (' da $since, $online online', false),
  ];
  @override
  Rich uploadingLine(String? who, String since) => [
    (who ?? 'Tu', true),
    (', dall\'app da $since', false),
  ];
  @override
  Rich staleLine(String? who, String? since) => [
    (who ?? 'Tu', true),
    (since == null ? ', nessun segnale' : ', nessun segnale da $since', false),
  ];
  @override
  String get stillEmpty => 'ancora vuoto';
  @override
  String get addressPending => 'L\'indirizzo compare quando il server è pronto.';

  @override
  String get freeTitle => 'Nessuno sta giocando';
  @override
  String playingTitle(String? who) => who == null ? 'Stai giocando' : '$who sta giocando';
  @override
  String uploadingTitle(String? who) => who == null ? 'Stai caricando' : '$who sta caricando';
  @override
  String staleTitle(String? who) =>
      who == null ? 'La tua sessione precedente non risponde' : 'L\'app di $who non risponde';
  @override
  String playingText(String since, int online, {String? saved}) =>
      'Da $since, $online online.${saved == null ? '' : ' Ultimo salvataggio $saved.'}';
  @override
  String uploadingText(String since) => 'Dall\'app, da $since. Al termine il server torna libero.';
  @override
  String staleText(String? at, {String? ago}) =>
      'Nessun segnale${at == null ? '' : ' dalle $at'}${ago == null ? '' : ' ($ago)'}. '
      'Possibile chiusura anomala o perdita di rete.';
  @override
  String lastSave(String who, String ago) => 'Ultimo salvataggio: $who, $ago';

  @override
  String get worldWhere => 'Dove si trova il mondo';
  @override
  String get safeOnHub => 'Al sicuro sull\'hub';
  @override
  String safeUpTo(String who, String at) => 'Tutto fino alle $at, salvato da $who';
  @override
  String maybeOnly(String who) => 'Forse solo sul PC di $who';
  @override
  String maybeAfter(String at) => 'Gli ultimi minuti di gioco dopo le $at';
  @override
  String waitAdvice(String who, {required bool force}) =>
      'Se aspetti, $who può tornare e salvarli. '
      'Se ${force ? 'forzi' : 'liberi il server'}, si riparte dall\'ultimo salvataggio.';
}

final class _En implements LockStrings {
  const _En();
  @override
  String get free => 'Free';
  @override
  String get playing => 'Playing';
  @override
  String get uploading => 'Uploading';
  @override
  String get stale => 'Not responding';
  @override
  String get you => 'you';

  @override
  String freeLine(String? who, String? when) =>
      who == null ? 'nobody has played yet' : '$who played${when == null ? '' : ' $when'}';
  @override
  Rich playingLine(String? who, String since, int online) => [
    (who ?? 'You', true),
    (' for $since, $online online', false),
  ];
  @override
  Rich uploadingLine(String? who, String since) => [
    (who ?? 'You', true),
    (', from the app for $since', false),
  ];
  @override
  Rich staleLine(String? who, String? since) => [
    (who ?? 'You', true),
    (since == null ? ', no signal' : ', no signal for $since', false),
  ];
  @override
  String get stillEmpty => 'still empty';
  @override
  String get addressPending => 'The address appears when the server is ready.';

  @override
  String get freeTitle => 'Nobody is playing';
  @override
  String playingTitle(String? who) => who == null ? 'You are playing' : '$who is playing';
  @override
  String uploadingTitle(String? who) => who == null ? 'You are uploading' : '$who is uploading';
  @override
  String staleTitle(String? who) =>
      who == null ? 'Your previous session is not responding' : '$who\'s app is not responding';
  @override
  String playingText(String since, int online, {String? saved}) =>
      'For $since, $online online.${saved == null ? '' : ' Last save $saved.'}';
  @override
  String uploadingText(String since) =>
      'From the app, for $since. The server is free again when it ends.';
  @override
  String staleText(String? at, {String? ago}) =>
      'No signal${at == null ? '' : ' since $at'}${ago == null ? '' : ' ($ago)'}. '
      'The app may have closed unexpectedly or lost the network.';
  @override
  String lastSave(String who, String ago) => 'Last save: $who, $ago';

  @override
  String get worldWhere => 'Where the world is';
  @override
  String get safeOnHub => 'Safe on the hub';
  @override
  String safeUpTo(String who, String at) => 'Everything up to $at, saved by $who';
  @override
  String maybeOnly(String who) => 'Maybe only on $who\'s PC';
  @override
  String maybeAfter(String at) => 'The last minutes of play after $at';
  @override
  String waitAdvice(String who, {required bool force}) =>
      'If you wait, $who can come back and save them. '
      'If you ${force ? 'force' : 'release the lock'}, it restarts from the last save.';
}
