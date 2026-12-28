// Texts of a server's page that only the app has: «Play», on the PC, transfer,
// actions, Java dialogs and settings.
import 'package:ms_l10n/ms_l10n.dart';

/// Sync operation (for the outcome titles).
enum SyncOpName { pull, push, verify }

abstract final class ServerStrings {
  static ServerStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  // --- common ---
  String get tabsLabel;
  String get tabOverview;
  String get tabHistory;

  String statsLabel(int added, int changed, int removed);

  // --- «Play» ---
  String get freeText;
  String get notifyMe;
  String get notifyOn;
  String lastSignal(String ago);
  String get mineTitle;
  String get mineText;
  String get staleMineText;
  String get resume;
  String wait(String who);
  String get willNotify;

  // --- on the PC ---
  String get onPc;
  String toDownload(int files);
  String get upToDate;
  String get folder;
  String get launchMissing;
  String copyBehind(int base, int head);
  String javaOldTitle(int have);
  String javaOldText(int need, int? better);
  String javaNoneTitle(int need);
  String javaNoneText(int need);
  String useJava(int major);

  // --- transfer ---
  String get transfer;
  String transferTitle(String phase, SyncOpName op, int? target);
  String filesOf(int done, int total);
  String bytesOf(String done, String total, String? speed);
  String eta(String d);
  String transferLabel(String name);

  // --- outcomes ---
  String pulledTitle(int n);
  String pulledText(int written, int deleted);
  String backupText(String dir);
  String pushedTitle(int n);
  String get nothingToPush;
  String keptText(int count, String first);
  String get verifyOkTitle;
  String verifyOkText(int files);
  String get verifyDiffTitle;
  String verifyDiffText(int changed, int missing, int extra);
  String failedTitle(SyncOpName op);
  String get dirtyTitle;
  String dirtyText({required bool diverged, required int changed, required int removed});
  String get uploadMine;
  String get downloadAnyway;

  // --- other actions ---
  String get more;
  String get change;
  String get folderLater;
  String firstDownload(String size);
  String get pull;
  String get push;
  String get verify;
  String get java;
  String get openFolder;

  // --- Java dialog ---
  String javaTitle(String name);
  String javaNeeds(int n);
  String get javaSearching;
  String get javaNone;
  String javaOption(int major);
  String get javaInPack;
  String get javaRescan;
  String get javaRecommended;

  // --- settings dialog ---
  String settingsTitle(String name);
  String get folderLabel;
  String get folderHint;

  String get forceFailed;
}

final class _It implements ServerStrings {
  const _It();
  @override
  String get tabsLabel => 'Sezioni del server';
  @override
  String get tabOverview => 'Panoramica';
  @override
  String get tabHistory => 'Storia';
  @override
  String statsLabel(int added, int changed, int removed) => _stats(
    added + changed + removed,
    (n) => n == 1 ? '1 file cambiato' : '$n file cambiati',
    'nessun cambiamento',
  );

  @override
  String get freeText =>
      'Il server si avvia su questo PC e gli altri giocatori possono entrare. Alla chiusura il '
      'mondo torna sull\'hub.';

  @override
  String get notifyMe => 'Avvisa quando è libero';

  @override
  String get notifyOn => 'Avviso attivo';
  @override
  String lastSignal(String ago) => 'Ultimo segnale $ago';
  @override
  String get mineTitle => 'Avviato a tuo nome, non in questa finestra';
  @override
  String get mineText =>
      'Se MineSync si è chiuso durante la partita, entro 90 secondi il server risulta “Non risponde” e si può riavviare.';
  @override
  String get staleMineText =>
      'MineSync si è chiuso mentre ospitavi. Riprendi per recuperare il mondo salvato su questo PC e caricarlo sull\'hub.';
  @override
  String get resume => 'Riprendi';

  @override
  String wait(String who) => 'Attendi $who';
  @override
  String get willNotify => 'Riceverai una notifica quando il server sarà libero.';

  @override
  String get onPc => 'Sul tuo PC';
  @override
  String toDownload(int files) => files == 1 ? '1 file da scaricare' : '$files file da scaricare';
  @override
  String get upToDate => 'Aggiornato';
  @override
  String get folder => 'Cartella';
  @override
  String get launchMissing => 'Nella cartella non c\'è un modo per avviare il server';
  @override
  String copyBehind(int base, int head) {
    final n = head - base;
    return base == 0
        ? 'Mai sincronizzata'
        : n == 1
        ? '1 aggiornamento da scaricare'
        : '$n aggiornamenti da scaricare';
  }

  @override
  String javaOldTitle(int have) => 'Java $have è troppo vecchio per questo modpack';
  @override
  String javaOldText(int need, int? better) => better == null
      ? 'Serve Java $need. Installalo (per esempio Eclipse Temurin), poi cercalo di nuovo da Java.'
      : 'Serve Java $need. Su questo PC è presente anche Java $better: selezionalo.';
  @override
  String javaNoneTitle(int need) => 'Nessun Java $need su questo PC';
  @override
  String javaNoneText(int need) =>
      'Il server richiede Java $need. Installalo (per esempio Eclipse Temurin), poi cercalo di '
      'nuovo da Java.';
  @override
  String useJava(int major) => 'Usa Java $major';

  @override
  String get transfer => 'Trasferimento';
  @override
  String transferTitle(String phase, SyncOpName op, int? target) => switch (phase) {
    'scan' => 'Controllo dei file…',
    'commit' => 'Completamento del caricamento…',
    'download' => 'Scaricamento degli aggiornamenti',
    'upload' => 'Caricamento sull\'hub',
    _ => switch (op) {
      SyncOpName.pull => 'Preparazione dello scaricamento…',
      SyncOpName.push => 'Preparazione del caricamento…',
      SyncOpName.verify => 'Rilettura di tutti i file…',
    },
  };
  @override
  String filesOf(int done, int total) => '$done di $total file';
  @override
  String bytesOf(String done, String total, String? speed) =>
      speed == null ? '$done di $total' : '$done di $total, $speed';
  @override
  String eta(String d) => 'Mancano circa $d';
  @override
  String transferLabel(String name) => 'Trasferimento di $name';

  @override
  String pulledTitle(int n) => 'Aggiornato alla versione $n';
  @override
  String pulledText(int written, int deleted) => '$written file scritti, $deleted rimossi.';
  @override
  String backupText(String dir) => 'Modifiche locali copiate in $dir.';
  @override
  String pushedTitle(int n) => 'Versione $n caricata';
  @override
  String get nothingToPush => 'Nessuna modifica da caricare: la copia locale coincide con l\'hub.';
  @override
  String keptText(int count, String first) =>
      '$count file non leggibili (es. $first): sull\'hub resta la versione precedente.';
  @override
  String get verifyOkTitle => 'Verifica completata';
  @override
  String verifyOkText(int files) => '$files file identici all\'ultima sincronizzazione.';
  @override
  String get verifyDiffTitle => 'Differenze rilevate';
  @override
  String verifyDiffText(int changed, int missing, int extra) =>
      'Rispetto all\'ultima sincronizzazione: $changed modificati, $missing mancanti, $extra '
      'nuovi.';
  @override
  String failedTitle(SyncOpName op) => switch (op) {
    SyncOpName.pull => 'Scaricamento non riuscito',
    SyncOpName.push => 'Caricamento non riuscito',
    SyncOpName.verify => 'Verifica non riuscita',
  };
  @override
  String get dirtyTitle => 'Modifiche non salvate su questo PC';
  @override
  String dirtyText({required bool diverged, required int changed, required int removed}) => diverged
      ? '$changed file modificati e $removed rimossi non ancora caricati. Nel frattempo è stato '
            'salvato un altro stato sull\'hub. Scaricando, le modifiche locali vengono prima '
            'copiate in un backup.'
      : '$changed file modificati e $removed rimossi non ancora caricati. Caricali sull\'hub prima '
            'di scaricare.';
  @override
  String get uploadMine => 'Carica le modifiche locali';
  @override
  String get downloadAnyway => 'Scarica e tieni un backup';

  @override
  String get more => 'Altro';
  @override
  String get change => 'Cambia';
  @override
  String get folderLater => 'Il server viene scaricato qui al primo avvio.';
  @override
  String firstDownload(String size) => '$size da scaricare al primo avvio';

  @override
  String get pull => 'Scarica dall\'hub';
  @override
  String get push => 'Carica sull\'hub';
  @override
  String get verify => 'Verifica integrità';
  @override
  String get java => 'Java';
  @override
  String get openFolder => 'Apri cartella';

  @override
  String javaTitle(String name) => 'Java per $name';
  @override
  String javaNeeds(int n) => n > 0
      ? 'Questo server richiede Java $n.'
      : 'Versione di Java richiesta non nota: di solito va bene la più recente.';
  @override
  String get javaSearching => 'Ricerca di Java su questo PC…';
  @override
  String get javaNone => 'Nessun Java trovato su questo PC.';
  @override
  String javaOption(int major) => major > 0 ? 'Java $major' : 'Java (versione ignota)';
  @override
  String get javaInPack => 'nel pacchetto del server';
  @override
  String get javaRescan => 'Cerca di nuovo';
  @override
  String get javaRecommended => 'consigliato';

  @override
  String settingsTitle(String name) => 'Impostazioni di $name';
  @override
  String get folderLabel => 'Cartella su questo PC';
  @override
  String get folderHint =>
      'Per spostare il server, sposta prima la cartella e poi indicala qui. Nessun file viene copiato.';

  @override
  String get forceFailed => 'Impossibile liberare il server';
}

final class _En implements ServerStrings {
  const _En();
  @override
  String get tabsLabel => 'Server sections';
  @override
  String get tabOverview => 'Overview';
  @override
  String get tabHistory => 'History';
  @override
  String statsLabel(int added, int changed, int removed) => _stats(
    added + changed + removed,
    (n) => n == 1 ? '1 file changed' : '$n files changed',
    'no changes',
  );

  @override
  String get freeText =>
      'The server starts on this PC and other players can join. When it closes, the world goes '
      'back to the hub.';

  @override
  String get notifyMe => 'Notify when free';

  @override
  String get notifyOn => 'Notification on';
  @override
  String lastSignal(String ago) => 'Last signal $ago';
  @override
  String get mineTitle => 'Started under your name, not in this window';
  @override
  String get mineText =>
      'If MineSync closed during the session, within 90 seconds the server shows “Not responding” and can be restarted.';
  @override
  String get staleMineText =>
      'MineSync closed while you were hosting. Resume to recover the world saved on this PC and upload it to the hub.';
  @override
  String get resume => 'Resume';

  @override
  String wait(String who) => 'Wait for $who';
  @override
  String get willNotify => 'You will be notified when the server is free.';

  @override
  String get onPc => 'On your PC';
  @override
  String toDownload(int files) => files == 1 ? '1 file to download' : '$files files to download';
  @override
  String get upToDate => 'Up to date';
  @override
  String get folder => 'Folder';
  @override
  String get launchMissing => 'Nothing in the folder can start the server';
  @override
  String copyBehind(int base, int head) {
    final n = head - base;
    return base == 0
        ? 'Never synced'
        : n == 1
        ? '1 update to download'
        : '$n updates to download';
  }

  @override
  String javaOldTitle(int have) => 'Java $have is too old for this modpack';
  @override
  String javaOldText(int need, int? better) => better == null
      ? 'Java $need is required. Install it (for example Eclipse Temurin), then search again from '
            'Java.'
      : 'Java $need is required. Java $better is also on this PC: select it.';
  @override
  String javaNoneTitle(int need) => 'No Java $need on this PC';
  @override
  String javaNoneText(int need) =>
      'The server requires Java $need. Install it (for example Eclipse Temurin), then search '
      'again from Java.';
  @override
  String useJava(int major) => 'Use Java $major';

  @override
  String get transfer => 'Transfer';
  @override
  String transferTitle(String phase, SyncOpName op, int? target) => switch (phase) {
    'scan' => 'Checking the files…',
    'commit' => 'Finishing the upload…',
    'download' => 'Downloading updates',
    'upload' => 'Uploading to the hub',
    _ => switch (op) {
      SyncOpName.pull => 'Preparing the download…',
      SyncOpName.push => 'Preparing the upload…',
      SyncOpName.verify => 'Re-reading every file…',
    },
  };
  @override
  String filesOf(int done, int total) => '$done of $total files';
  @override
  String bytesOf(String done, String total, String? speed) =>
      speed == null ? '$done of $total' : '$done of $total, $speed';
  @override
  String eta(String d) => 'About $d left';
  @override
  String transferLabel(String name) => 'Transfer of $name';

  @override
  String pulledTitle(int n) => 'Updated to version $n';
  @override
  String pulledText(int written, int deleted) => '$written files written, $deleted removed.';
  @override
  String backupText(String dir) => 'Local changes copied to $dir.';
  @override
  String pushedTitle(int n) => 'Version $n uploaded';
  @override
  String get nothingToPush => 'No changes to upload: the local copy matches the hub.';
  @override
  String keptText(int count, String first) =>
      '$count unreadable files (e.g. $first): the hub keeps their previous version.';
  @override
  String get verifyOkTitle => 'Check passed';
  @override
  String verifyOkText(int files) => '$files files match the last sync.';
  @override
  String get verifyDiffTitle => 'Differences found';
  @override
  String verifyDiffText(int changed, int missing, int extra) =>
      'Compared with the last sync: $changed changed, $missing missing, $extra new.';
  @override
  String failedTitle(SyncOpName op) => switch (op) {
    SyncOpName.pull => 'Download failed',
    SyncOpName.push => 'Upload failed',
    SyncOpName.verify => 'Check failed',
  };
  @override
  String get dirtyTitle => 'Unsaved changes on this PC';
  @override
  String dirtyText({required bool diverged, required int changed, required int removed}) => diverged
      ? '$changed changed and $removed removed files not uploaded yet. Meanwhile, a different '
            'state was saved to the hub. Downloading first copies the local changes to a backup.'
      : '$changed changed and $removed removed files not uploaded yet. Upload them to the hub '
            'before downloading.';
  @override
  String get uploadMine => 'Upload local changes';
  @override
  String get downloadAnyway => 'Download and keep a backup';

  @override
  String get more => 'More';
  @override
  String get change => 'Change';
  @override
  String get folderLater => 'The server is downloaded here on first start.';
  @override
  String firstDownload(String size) => '$size to download on first start';

  @override
  String get pull => 'Download from the hub';
  @override
  String get push => 'Upload to the hub';
  @override
  String get verify => 'Check integrity';
  @override
  String get java => 'Java';
  @override
  String get openFolder => 'Open folder';

  @override
  String javaTitle(String name) => 'Java for $name';
  @override
  String javaNeeds(int n) => n > 0
      ? 'This server requires Java $n.'
      : 'Required Java version unknown: the newest usually works.';
  @override
  String get javaSearching => 'Searching for Java on this PC…';
  @override
  String get javaNone => 'No Java found on this PC.';
  @override
  String javaOption(int major) => major > 0 ? 'Java $major' : 'Java (unknown version)';
  @override
  String get javaInPack => 'inside the server package';
  @override
  String get javaRescan => 'Search again';
  @override
  String get javaRecommended => 'recommended';

  @override
  String settingsTitle(String name) => '$name settings';
  @override
  String get folderLabel => 'Folder on this PC';
  @override
  String get folderHint =>
      'To move the server, move the folder first and then select it here. No files are copied.';

  @override
  String get forceFailed => 'Unable to free the server';
}

String _stats(int n, String Function(int) some, String none) => n == 0 ? none : some(n);
