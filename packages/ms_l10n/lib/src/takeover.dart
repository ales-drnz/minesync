// Taking a server from whoever holds it (force) and freeing one that does not
// respond (release): what is asked before.
import 'format.dart';
import 'lang.dart';

abstract final class TakeoverStrings {
  static TakeoverStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  /// "Step 1 of 2"; [admin] where only an admin may.
  String step(int n, int of, {bool admin = false});

  /// Goes on to the next question.
  String get next;
  String get dontForce;
  String get cannotUndo;

  // --- force and play, from the app ---
  String get forcePlay;
  String forceTitle(String server);

  /// [others] are the players besides [who]; [uploading] where nobody plays and
  /// the server is held only to upload.
  Rich forceLive(String who, int others, {bool uploading = false});

  /// [since] is how long ago the last signal came, null if never.
  Rich forceStale(String who, String? since);
  String safeUpTo(String at, {String? ago});
  String get risk;
  String riskOf(String who, {bool uploading = false});
  String contactFirst(String who);
  String waitFirst(String who);
  String get forcePlayTitle;
  String disconnected(int others, {bool uploading = false});
  String get mayLose;
  String mayLoseWhat({bool uploading = false});
  String get lastOnHub;
  String get then;
  String restartsHere(String server);

  // --- force the release, from the hub ---
  String get forceRelease;
  String forceReleaseTitle(String server);
  String forceReleaseBody(String who, int online, {bool uploading = false});
  String get forceReleaseSure;
  String forceReleaseThen(String who);

  /// Beside the button: what it does, or why it is off for who is not an admin.
  String forceReleaseNote(String who, {required bool admin});

  // --- release a lock that does not respond ---
  String get release;
  String releaseTitle(String? who);
  String releaseBody(String? who);
  String get releaseNote;
  String released(String server);
}

final class _It implements TakeoverStrings {
  const _It();
  @override
  String step(int n, int of, {bool admin = false}) =>
      'Passaggio $n di $of${admin ? ', solo admin' : ''}';
  @override
  String get next => 'Continua…';
  @override
  String get dontForce => 'Non forzare';
  @override
  String get cannotUndo => 'Questa azione non si può annullare.';

  @override
  String get forcePlay => 'Forza e gioca';
  @override
  String forceTitle(String server) => 'Forzare $server?';
  @override
  Rich forceLive(String who, int others, {bool uploading = false}) => [
    if (uploading) ...[
      ('$who sta caricando dall\'app', true),
      ('. Se forzi, il caricamento si interrompe e il server passa a te.', false),
    ] else ...[
      ('$who sta giocando ora', true),
      (
        '${switch (others) {
          0 => '',
          1 => ', con un altro giocatore',
          _ => ', con altri $others giocatori',
        }}. Se forzi, la sua sessione si interrompe e il server passa a te.',
        false,
      ),
    ],
  ];
  @override
  Rich forceStale(String who, String? since) => [
    ('L\'app di $who non risponde', true),
    (
      '${since == null ? '' : ' da $since'}. Se forzi, il server si libera e puoi ospitarlo tu.',
      false,
    ),
  ];
  @override
  String safeUpTo(String at, {String? ago}) =>
      'tutto fino all\'ultimo salvataggio, delle $at${ago == null ? '' : ' ($ago)'}';
  @override
  String get risk => 'Rischio';
  @override
  String riskOf(String who, {bool uploading = false}) => uploading
      ? 'Le modifiche che $who sta caricando non arrivano sull\'hub'
      : '$who perde al massimo i minuti di gioco non ancora salvati';
  @override
  String contactFirst(String who) => 'Contatta prima $who. Forza solo se il suo PC è bloccato.';
  @override
  String waitFirst(String who) => 'Se aspetti, $who può tornare e salvare gli ultimi minuti.';
  @override
  String get forcePlayTitle => 'Forzare e giocare?';
  @override
  String disconnected(int others, {bool uploading = false}) => switch (others) {
    _ when uploading => 'il caricamento si interrompe subito',
    0 => 'viene disconnesso subito',
    1 => 'viene disconnesso subito, con un altro giocatore',
    _ => 'viene disconnesso subito, con altri $others giocatori',
  };
  @override
  String get mayLose => 'Può perdere';
  @override
  String mayLoseWhat({bool uploading = false}) => uploading
      ? 'le modifiche che sta caricando'
      : 'al massimo i minuti di gioco non ancora salvati';
  @override
  String get lastOnHub => 'Ultimo salvataggio sull\'hub';
  @override
  String get then => 'Poi';
  @override
  String restartsHere(String server) => '$server riparte sul tuo PC da quel salvataggio';

  @override
  String get forceRelease => 'Forza rilascio';
  @override
  String forceReleaseTitle(String server) => 'Forzare il rilascio di $server?';
  @override
  String forceReleaseBody(String who, int online, {bool uploading = false}) => uploading
      ? '$who sta caricando dall\'app. Il caricamento si interrompe e le modifiche restano sul suo PC.'
      : '$who sta ospitando${online > 0 ? ' con $online online' : ''}. Il server si ferma e il mondo '
            'resta sul suo PC: le modifiche non salvate non arrivano sull\'hub.';
  @override
  String get forceReleaseSure => 'Confermare il rilascio forzato?';
  @override
  String forceReleaseThen(String who) =>
      'Chi gioca dopo riparte dall\'ultimo salvataggio sull\'hub. Le modifiche successive di $who '
      'restano solo sul suo PC.';
  @override
  String forceReleaseNote(String who, {required bool admin}) => admin
      ? 'Interrompe la sessione di $who: il server si ferma e il mondo resta sul suo PC.'
      : 'Solo un admin può forzare un server in uso. Chiedi a $who di chiudere dall\'app.';

  @override
  String get release => 'Libera il server';
  @override
  String releaseTitle(String? who) =>
      who == null ? 'Liberare il server?' : 'Liberare il server in uso da $who?';
  @override
  String releaseBody(String? who) =>
      'Chi gioca dopo riparte dall\'ultimo salvataggio sull\'hub. '
      '${who == null ? 'Se la tua app è ancora aperta, le modifiche successive restano sul tuo PC.' : 'Se l\'app di $who è ancora aperta, le modifiche successive restano sul suo PC.'}';
  @override
  String get releaseNote => 'Un server che non risponde può essere liberato da chiunque.';
  @override
  String released(String server) => '$server è di nuovo libero';
}

final class _En implements TakeoverStrings {
  const _En();
  @override
  String step(int n, int of, {bool admin = false}) =>
      'Step $n of $of${admin ? ', admins only' : ''}';
  @override
  String get next => 'Continue…';
  @override
  String get dontForce => 'Don\'t force';
  @override
  String get cannotUndo => 'This cannot be undone.';

  @override
  String get forcePlay => 'Force and play';
  @override
  String forceTitle(String server) => 'Force $server?';
  @override
  Rich forceLive(String who, int others, {bool uploading = false}) => [
    if (uploading) ...[
      ('$who is uploading from the app', true),
      ('. If you force, the upload stops and the server passes to you.', false),
    ] else ...[
      ('$who is playing right now', true),
      (
        '${switch (others) {
          0 => '',
          1 => ', with 1 other player',
          _ => ', with $others other players',
        }}. If you force, their session stops and the server passes to you.',
        false,
      ),
    ],
  ];
  @override
  Rich forceStale(String who, String? since) => [
    ('$who\'s app is not responding', true),
    (
      '${since == null ? '' : ' for $since'}. If you force, the server is freed and you can host it.',
      false,
    ),
  ];
  @override
  String safeUpTo(String at, {String? ago}) =>
      'everything up to the last save, at $at${ago == null ? '' : ' ($ago)'}';
  @override
  String get risk => 'Risk';
  @override
  String riskOf(String who, {bool uploading = false}) => uploading
      ? 'The changes $who is uploading do not reach the hub'
      : '$who loses at most the minutes of play not saved yet';
  @override
  String contactFirst(String who) => 'Contact $who first. Force only if their PC is stuck.';
  @override
  String waitFirst(String who) => 'If you wait, $who can come back and save the last minutes.';
  @override
  String get forcePlayTitle => 'Force and play?';
  @override
  String disconnected(int others, {bool uploading = false}) => switch (others) {
    _ when uploading => 'the upload stops immediately',
    0 => 'is disconnected immediately',
    1 => 'is disconnected immediately, with 1 other player',
    _ => 'is disconnected immediately, with $others other players',
  };
  @override
  String get mayLose => 'May lose';
  @override
  String mayLoseWhat({bool uploading = false}) =>
      uploading ? 'the changes being uploaded' : 'at most the minutes of play not saved yet';
  @override
  String get lastOnHub => 'Last save on the hub';
  @override
  String get then => 'Then';
  @override
  String restartsHere(String server) => '$server restarts on your PC from that save';

  @override
  String get forceRelease => 'Force release';
  @override
  String forceReleaseTitle(String server) => 'Force release of $server?';
  @override
  String forceReleaseBody(String who, int online, {bool uploading = false}) => uploading
      ? '$who is uploading from the app. The upload stops and the changes stay on their PC.'
      : '$who is hosting${online > 0 ? ' with $online online' : ''}. The server stops and the world '
            'stays on their PC: unsaved changes do not reach the hub.';
  @override
  String get forceReleaseSure => 'Confirm forced release?';
  @override
  String forceReleaseThen(String who) =>
      'Whoever plays next starts from the last save on the hub. $who\'s later changes stay only on '
      'their PC.';
  @override
  String forceReleaseNote(String who, {required bool admin}) => admin
      ? 'Ends $who\'s session: the server stops and the world stays on their PC.'
      : 'Only an admin can force a live lock. Ask $who to close from the app.';

  @override
  String get release => 'Release the lock';
  @override
  String releaseTitle(String? who) => who == null ? 'Release your lock?' : 'Release $who\'s lock?';
  @override
  String releaseBody(String? who) =>
      'Whoever plays next starts from the last save on the hub. '
      '${who == null ? 'If your app is still open, later changes stay on your PC.' : 'If $who\'s app is still open, later changes stay on their PC.'}';
  @override
  String get releaseNote => 'Anyone can release a lock that is not responding.';
  @override
  String released(String server) => '$server lock released';
}
