// Texts of the other dialogs: lock override, update ready, unexpected errors.
import 'package:ms_l10n/ms_l10n.dart';

abstract final class DialogsStrings {
  static DialogsStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  // lock override

  /// [ago] null: the save is from another day, [time] already says so.
  String lastSafeValue(String? ago, String time);
  String get forceStep2;
  String thenValue(String server);

  // update
  String updateTitle(String version);
  String updateFoundTitle(String version);
  String get updateDownloading;
  String get updateFailed;
  String get updateText;
  String get updateNotes;
  String get updateHint;
  String get notNow;

  // unexpected errors and unclean shutdown
  String get errorTitle;
  String get errorText;
  String errorRef(String id);
  String get copyDetails;
  String get openLogs;
  String get detailsCopied;
  String get uncleanTitle;
  String uncleanText(String? version);
  String get restartNow;
}

final class _It implements DialogsStrings {
  const _It();
  @override
  String lastSafeValue(String? ago, String time) =>
      'tutto fino all\'ultimo salvataggio, delle $time${ago == null ? '' : ' ($ago)'}';
  @override
  String get forceStep2 => 'Conferma 2 di 2';
  @override
  String thenValue(String server) => '$server riparte sul tuo PC da quel salvataggio';
  @override
  String updateTitle(String version) => 'MineSync $version è pronto';
  @override
  String updateFoundTitle(String version) => 'È disponibile MineSync $version';
  @override
  String get updateDownloading =>
      'Il download è in corso: quando finisce puoi riavviare da qui. Se chiudi, continua in '
      'background.';
  @override
  String get updateFailed =>
      'Download non riuscito. MineSync riprova da solo più tardi e intanto funziona come sempre.';
  @override
  String get updateText =>
      'Aggiornamento scaricato, firma verificata. Il riavvio richiede pochi secondi.';
  @override
  String get updateNotes => 'Novità';
  @override
  String get updateHint => 'MineSync non si riavvia mai mentre ospiti un server.';
  @override
  String get notNow => 'Non ora';
  @override
  String get errorTitle => 'Qualcosa è andato storto';
  @override
  String get errorText =>
      'MineSync ha incontrato un errore imprevisto. Puoi continuare a usarlo; se il problema si ripete copia i dettagli e mandali a chi gestisce l\'hub.';
  @override
  String errorRef(String id) => 'Riferimento: $id';
  @override
  String get copyDetails => 'Copia dettagli';
  @override
  String get openLogs => 'Apri cartella dei log';
  @override
  String get detailsCopied => 'Dettagli copiati negli appunti';
  @override
  String get uncleanTitle => 'MineSync si è chiuso in modo inatteso';
  @override
  String uncleanText(String? version) =>
      'L\'ultima volta${version == null ? '' : ' (versione $version)'} l\'app non si è chiusa normalmente. Se è successo da sola, copia i dettagli e mandali a chi gestisce l\'hub: aiutano a capire cosa è successo.';
  @override
  String get restartNow => 'Riavvia ora';
}

final class _En implements DialogsStrings {
  const _En();
  @override
  String lastSafeValue(String? ago, String time) =>
      'everything up to the last save, at $time${ago == null ? '' : ' ($ago)'}';
  @override
  String get forceStep2 => 'Confirm 2 of 2';
  @override
  String thenValue(String server) => '$server restarts on your PC from that save';
  @override
  String updateTitle(String version) => 'MineSync $version is ready';
  @override
  String updateFoundTitle(String version) => 'MineSync $version is available';
  @override
  String get updateDownloading =>
      'The download is in progress: when it ends you can restart from here. If you close this, it '
      'goes on in the background.';
  @override
  String get updateFailed =>
      'The download failed. MineSync tries again later by itself and works as usual meanwhile.';
  @override
  String get updateText => 'Update downloaded, signature verified. Restarting takes a few seconds.';
  @override
  String get updateNotes => 'What\'s new';
  @override
  String get updateHint => 'MineSync never restarts while you host a server.';
  @override
  String get notNow => 'Not now';
  @override
  String get errorTitle => 'Something went wrong';
  @override
  String get errorText =>
      'MineSync hit an unexpected error. You can keep using it; if it happens again, copy the details and send them to whoever runs the hub.';
  @override
  String errorRef(String id) => 'Reference: $id';
  @override
  String get copyDetails => 'Copy details';
  @override
  String get openLogs => 'Open log folder';
  @override
  String get detailsCopied => 'Details copied to the clipboard';
  @override
  String get uncleanTitle => 'MineSync closed unexpectedly';
  @override
  String uncleanText(String? version) =>
      'Last time${version == null ? '' : ' (version $version)'} the app did not close normally. If it happened by itself, copy the details and send them to whoever runs the hub: they help find out what happened.';
  @override
  String get restartNow => 'Restart now';
}
