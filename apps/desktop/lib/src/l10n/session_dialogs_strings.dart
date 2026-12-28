// Texts of the dialogs of a session: conflict with local changes, closing
// during a session, EULA, missing Java and other startup errors, server crash,
// session ended.
import 'package:ms_l10n/ms_l10n.dart';

abstract final class SessionDialogsStrings {
  static SessionDialogsStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  // conflict
  String get conflictTitle;
  String conflictText(String server);
  String get changedFiles;
  String get removedFiles;
  String get useHub;
  String get useHubText;
  String get keepMine;
  String get keepMineText;
  String get conflict2Title;
  String get conflict2Text;
  String get uploading;
  String uploadingValue(int changed, int removed);
  String get replaced;
  String replacedValue(String? lastAuthor);
  String get goBack;
  String get goBackValue;
  String get conflict2Hint;
  String get noGoBack;
  String get confirmKeepMine;

  // closing during a session
  String get quitTitle;
  String quitText(String server);
  String get quitStepPlayers;
  String get quitStepSave;
  String get quitStepUpload;
  String get quitStepRelease;
  String get quitDone;
  String get quitNow;
  String get quitClose;
  String get quitHint;
  String get quitBackground;

  // EULA
  String get eulaTitle;
  String eulaText(String server);
  String get eulaRead;
  String get eulaHint;
  String get eulaAccept;

  // missing Java and other startup errors
  String javaTitle(int major);
  String javaText(String server, int major);
  String get nothingTouched;

  /// [freed]: the server was taken and given back.
  String nothingTouchedText({required bool freed});
  String javaHint(int major);
  String get goToServer;
  String startErrorTitle(String server);
  String get noLaunchText;
  String get eulaDeclinedText;
  String get guardMissingText;
  String get serverStillRunningText;

  // crash
  String get crashTitle;
  String crashText(String server, String time, {required bool restarting});
  String crashRestarting(int attempt, int max);
  String get crashOom;
  String crashConfig(String server);
  String get console;
  String get dontRestart;

  // session ended
  String get endedTitle;
  String endedText(String server);

  /// The last save is only on this PC.
  String get notUploadedTitle;
  String notUploadedTodo({required bool hubFull});

  /// End of session with the final upload failed.
  String endedNotUploaded(String server);
  String get endedDuration;
  String get endedPlayers;
  String get endedLastSave;
  String get endedNoSave;
  String get playAgain;
}

final class _It implements SessionDialogsStrings {
  const _It();
  @override
  String get conflictTitle => 'Modifiche non salvate su questo PC';
  @override
  String conflictText(String server) =>
      '$server ha modifiche su questo PC che non sono mai arrivate sull\'hub. Nessun file è andato '
      'perso. Con quale versione si va avanti?';
  @override
  String get changedFiles => 'File cambiati';
  @override
  String get removedFiles => 'File eliminati';
  @override
  String get useHub => 'Usa la versione dell\'hub';
  @override
  String get useHubText =>
      'Le modifiche locali vengono copiate in un backup su questo PC, poi si scarica la versione '
      'dell\'hub.';
  @override
  String get keepMine => 'Carica le modifiche locali come nuova versione…';
  @override
  String get keepMineText => 'Diventano la versione che scaricano tutti. Serve un\'altra conferma.';
  @override
  String get conflict2Title => 'Sostituire la versione dell\'hub per tutti?';
  @override
  String get conflict2Text =>
      'Le modifiche locali diventano la versione scaricata da chiunque giochi da questo momento.';
  @override
  String get uploading => 'Da caricare';
  @override
  String uploadingValue(int changed, int removed) => '$changed file cambiati, $removed eliminati';
  @override
  String get replaced => 'Da sostituire';
  @override
  String replacedValue(String? lastAuthor) =>
      'la versione attuale dell\'hub${lastAuthor == null ? '' : ' ($lastAuthor)'}';
  @override
  String get goBack => 'Per tornare indietro';
  @override
  String get goBackValue =>
      'la versione sostituita resta nella Storia e un admin può ripristinarla';
  @override
  String get conflict2Hint =>
      'I progressi di chi ha giocato dopo di te restano esclusi finché un admin non li ripristina. '
      'Nel dubbio, torna indietro e scegli la versione dell\'hub.';
  @override
  String get noGoBack => 'Torna indietro';
  @override
  String get confirmKeepMine => 'Carica le modifiche locali';
  @override
  String get quitTitle => 'Arresto e salvataggio in corso…';
  @override
  String quitText(String server) =>
      'MineSync è stato chiuso mentre $server era acceso. Arresto regolare in corso, per '
      'caricare il mondo sull\'hub.';
  @override
  String get quitStepPlayers => 'Avviso ai giocatori';
  @override
  String get quitStepSave => 'Salvataggio del mondo';
  @override
  String get quitStepUpload => 'Caricamento sull\'hub';
  @override
  String get quitStepRelease => 'Rilascio del server';
  @override
  String get quitDone => 'fatto';
  @override
  String get quitNow => 'in corso';
  @override
  String get quitClose => 'Chiudi MineSync';
  @override
  String get quitHint =>
      'Non spegnere il PC. Di solito serve meno di un minuto. MineSync si chiude al termine.';
  @override
  String get quitBackground => 'Continua in background';
  @override
  String get eulaTitle => 'Accetta l\'EULA di Minecraft';
  @override
  String eulaText(String server) =>
      'Per ospitare un server, Minecraft richiede di accettare i termini di Mojang (EULA). '
      'L\'accettazione vale una sola volta per $server.';
  @override
  String get eulaRead => 'Leggi l\'EULA di Minecraft';
  @override
  String get eulaHint =>
      'L\'accettazione scrive eula=true nel file eula.txt della cartella del server. Senza, il '
      'server si ferma subito all\'avvio.';
  @override
  String get eulaAccept => 'Accetto e avvio';
  @override
  String javaTitle(int major) => 'Manca Java $major';
  @override
  String javaText(String server, int major) =>
      '$server richiede Java $major. Su questo PC non c\'è una versione adatta.';
  @override
  String get nothingTouched => 'Nessuna modifica';
  @override
  String nothingTouchedText({required bool freed}) =>
      'La tua copia e il mondo sull\'hub sono invariati.'
      '${freed ? ' Il server è di nuovo libero.' : ''}';
  @override
  String javaHint(int major) =>
      'Installa Java $major (per esempio Temurin, da adoptium.net) e premi Riprova, oppure '
      'sceglilo nella pagina del server, sotto Sul tuo PC.';
  @override
  String get goToServer => 'Vai al server';
  @override
  String startErrorTitle(String server) => 'Impossibile avviare $server';
  @override
  String get noLaunchText =>
      'Nella cartella non c\'è un modo per avviare il server: nessuno script di avvio e nessun '
      'jar.';
  @override
  String get eulaDeclinedText => 'Senza l\'EULA accettata il server non può partire.';
  @override
  String get guardMissingText =>
      'Manca un componente di MineSync (minesync-guard). Reinstalla l\'app.';
  @override
  String get serverStillRunningText =>
      'In questa cartella c\'è ancora un server avviato prima, in uso o in chiusura. Aspetta che si chiuda e riprova.';
  @override
  String get crashTitle => 'Chiusura imprevista del server';
  @override
  String crashText(String server, String time, {required bool restarting}) =>
      '$server è andato in crash alle $time. MineSync carica il mondo sull\'hub'
      '${restarting ? ', poi riavvia il server' : ''}.';
  @override
  String crashRestarting(int attempt, int max) =>
      'Riavvio in corso, tentativo $attempt di $max. I giocatori possono rientrare a breve.';
  @override
  String get crashOom =>
      'Probabile memoria esaurita. Se ricapita, aumenta la memoria nella pagina del server, sotto Sul tuo PC.';
  @override
  String crashConfig(String server) =>
      'Chiusure ripetute: probabile problema di configurazione di $server. Il riavvio automatico '
      'è sospeso. Controlla la console per i dettagli.';
  @override
  String get console => 'Console';
  @override
  String get dontRestart => 'Non riavviare';
  @override
  String get endedTitle => 'Sessione terminata';
  @override
  String endedText(String server) =>
      'Mondo salvato sull\'hub. $server è di nuovo libero per tutti.';
  @override
  String get notUploadedTitle => 'Ultimo salvataggio non caricato';
  @override
  String notUploadedTodo({required bool hubFull}) =>
      '${hubFull ? 'chiedi a un admin di liberare spazio sull\'hub' : 'aspetta che l\'hub sia raggiungibile'}'
      ', poi premi Gioca da questo PC: il mondo viene caricato prima dell\'avvio';
  @override
  String endedNotUploaded(String server) =>
      'Il mondo aggiornato non è arrivato sull\'hub: resta su questo PC. Per gli altri $server '
      'risulta ancora tuo, così nessuno gioca su un mondo vecchio.';
  @override
  String get endedDuration => 'Durata';
  @override
  String get endedPlayers => 'Giocatori';
  @override
  String get endedLastSave => 'Ultimo salvataggio';
  @override
  String get endedNoSave => 'nessuna modifica da caricare';
  @override
  String get playAgain => 'Gioca ancora';
}

final class _En implements SessionDialogsStrings {
  const _En();
  @override
  String get conflictTitle => 'Unsaved changes on this PC';
  @override
  String conflictText(String server) =>
      '$server has changes on this PC that never reached the hub. No files were lost. Which version '
      'goes on?';
  @override
  String get changedFiles => 'Changed files';
  @override
  String get removedFiles => 'Deleted files';
  @override
  String get useHub => 'Use the hub version';
  @override
  String get useHubText =>
      'Local changes are copied to a backup on this PC, then the hub version is downloaded.';
  @override
  String get keepMine => 'Upload local changes as a new version…';
  @override
  String get keepMineText => 'They become the version everyone downloads. One more confirmation.';
  @override
  String get conflict2Title => 'Replace the hub version for everyone?';
  @override
  String get conflict2Text =>
      'The local changes become the version downloaded by everyone who plays from now on.';
  @override
  String get uploading => 'To upload';
  @override
  String uploadingValue(int changed, int removed) => '$changed changed files, $removed deleted';
  @override
  String get replaced => 'To replace';
  @override
  String replacedValue(String? lastAuthor) =>
      'the current hub version${lastAuthor == null ? '' : ' ($lastAuthor)'}';
  @override
  String get goBack => 'To go back';
  @override
  String get goBackValue => 'the replaced version stays in the History and an admin can restore it';
  @override
  String get conflict2Hint =>
      'Progress made by anyone who played after you stays out until an admin restores it. When in '
      'doubt, go back and choose the hub version.';
  @override
  String get noGoBack => 'Go back';
  @override
  String get confirmKeepMine => 'Upload local changes';
  @override
  String get quitTitle => 'Stopping and saving…';
  @override
  String quitText(String server) =>
      'MineSync was closed while $server was running. Shutting down cleanly so the world reaches '
      'the hub.';
  @override
  String get quitStepPlayers => 'Notifying players';
  @override
  String get quitStepSave => 'Saving the world';
  @override
  String get quitStepUpload => 'Uploading to the hub';
  @override
  String get quitStepRelease => 'Releasing the server';
  @override
  String get quitDone => 'done';
  @override
  String get quitNow => 'in progress';
  @override
  String get quitClose => 'Close MineSync';
  @override
  String get quitHint =>
      'Keep the PC on. This usually takes less than a minute. MineSync closes when done.';
  @override
  String get quitBackground => 'Continue in the background';
  @override
  String get eulaTitle => 'Accept the Minecraft EULA';
  @override
  String eulaText(String server) =>
      'To host a server, Minecraft requires accepting Mojang\'s terms (EULA). This is needed only '
      'once for $server.';
  @override
  String get eulaRead => 'Read the Minecraft EULA';
  @override
  String get eulaHint =>
      'Accepting writes eula=true to the eula.txt file in the server folder. Without it, the '
      'server stops right after starting.';
  @override
  String get eulaAccept => 'Accept and start';
  @override
  String javaTitle(int major) => 'Java $major is missing';
  @override
  String javaText(String server, int major) =>
      '$server requires Java $major. No suitable version found on this PC.';
  @override
  String get nothingTouched => 'Nothing changed';
  @override
  String nothingTouchedText({required bool freed}) =>
      'Your copy and the world on the hub are unchanged.'
      '${freed ? ' The server is free again.' : ''}';
  @override
  String javaHint(int major) =>
      'Install Java $major (for example Temurin, from adoptium.net) and press Try again, or pick '
      'it on the page of the server, under On your PC.';
  @override
  String get goToServer => 'Go to the server';
  @override
  String startErrorTitle(String server) => 'Unable to start $server';
  @override
  String get noLaunchText =>
      'The folder has no way to start the server: no launch script and no jar.';
  @override
  String get eulaDeclinedText => 'The server can\'t start without accepting the EULA.';
  @override
  String get guardMissingText =>
      'A MineSync component is missing (minesync-guard). Reinstall the app.';
  @override
  String get serverStillRunningText =>
      'A server started earlier is still running in this folder, in use or closing. Wait for it to close and try again.';
  @override
  String get crashTitle => 'Server closed unexpectedly';
  @override
  String crashText(String server, String time, {required bool restarting}) =>
      '$server crashed at $time. MineSync uploads the world to the hub'
      '${restarting ? ', then restarts the server' : ''}.';
  @override
  String crashRestarting(int attempt, int max) =>
      'Restarting, attempt $attempt of $max. Players can rejoin shortly.';
  @override
  String get crashOom =>
      'Likely out of memory. If it happens again, raise the memory on the page of the server, under On your PC.';
  @override
  String crashConfig(String server) =>
      'Repeated crashes: likely a configuration problem with $server. Automatic restart is '
      'paused. Check the console for details.';
  @override
  String get console => 'Console';
  @override
  String get dontRestart => 'Don\'t restart';
  @override
  String get endedTitle => 'Session ended';
  @override
  String endedText(String server) => 'World saved to the hub. $server is free for everyone again.';
  @override
  String get notUploadedTitle => 'Last save not uploaded';
  @override
  String notUploadedTodo({required bool hubFull}) =>
      '${hubFull ? 'ask an admin to free space on the hub' : 'wait until the hub is reachable'}'
      ', then press Play on this PC: the world is uploaded before the start';
  @override
  String endedNotUploaded(String server) =>
      'The latest world did not reach the hub: it stays on this PC. For the others $server is still '
      'yours, so nobody plays on an old world.';
  @override
  String get endedDuration => 'Duration';
  @override
  String get endedPlayers => 'Players';
  @override
  String get endedLastSave => 'Last save';
  @override
  String get endedNoSave => 'no changes to upload';
  @override
  String get playAgain => 'Play again';
}
