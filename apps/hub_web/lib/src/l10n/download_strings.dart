// Texts of the desktop app Download page.
import 'package:ms_l10n/ms_l10n.dart';
import 'package:ms_protocol/ms_protocol.dart';

abstract final class DownloadStrings {
  static DownloadStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  String get pageTitle;
  String get title;
  String get lead;
  String get forThisPc;
  String appFor(String os, String? version);
  String osName(DlOs os);
  String osDetail(DlOs os);
  String downloadFor(String os);
  String get download;
  String get signedSums;
  String get stepsTitle;
  String get step1;
  String get step1Text;
  String get step2;
  String step2Text(String hub);
  String get step3;
  String get step3Text;
  String get allPlatforms;
  String get integrity;
  String get integrityHide;
  String get copyHash;
  String get phoneTitle;
  String get phoneText;
  String get noneTitle;
  String get noneAdmin;
  String get noneMember;
  String get loadError;
}

final class _It implements DownloadStrings {
  const _It();
  @override
  String get pageTitle => 'Download';
  @override
  String get title => 'Scarica MineSync';
  @override
  String get lead =>
      'Con Gioca l\'app scarica l\'ultima versione del mondo dall\'hub, avvia il server '
      'e al termine salva le modifiche sull\'hub.';
  @override
  String get forThisPc => 'Per questo PC';
  @override
  String appFor(String os, String? version) => '${['MineSync', ?version].join(' ')} per $os';
  @override
  String osName(DlOs os) => switch (os) {
    DlOs.windows => 'Windows',
    DlOs.macos => 'macOS',
    DlOs.linux => 'Linux',
  };
  @override
  String osDetail(DlOs os) => switch (os) {
    DlOs.windows => 'Windows 10 e 11, 64 bit',
    DlOs.macos => 'macOS 12 o più recente',
    DlOs.linux => 'Qualsiasi distribuzione recente',
  };
  @override
  String downloadFor(String os) => 'Scarica per $os';
  @override
  String get download => 'Scarica';
  @override
  String get signedSums => 'checksum firmati';
  @override
  String get stepsTitle => 'Primi passi';
  @override
  String get step1 => 'Installa e apri';
  @override
  String get step1Text => 'Avvia il file scaricato. Su Linux rendi eseguibile l\'AppImage.';
  @override
  String get step2 => 'Conferma l\'hub';
  @override
  String step2Text(String hub) => 'L\'app propone già questo hub ($hub). Premi Connetti.';
  @override
  String get step3 => 'Scegli il server e premi Gioca';
  @override
  String get step3Text =>
      'L\'app scarica il mondo, avvia il server e mostra l\'indirizzo da condividere con gli altri giocatori.';
  @override
  String get allPlatforms => 'Tutte le piattaforme';
  @override
  String get integrity => 'Verifica l\'integrità (SHA-256)';
  @override
  String get integrityHide => 'Nascondi SHA-256';
  @override
  String get copyHash => 'Copia SHA-256';
  @override
  String get phoneTitle => 'Da telefono';
  @override
  String get phoneText =>
      'Da qui si seguono server, storia e giocatori. Per giocare e ospitare serve l\'app su '
      'un PC.';
  @override
  String get noneTitle => 'Nessun download su questo hub';
  @override
  String get noneAdmin =>
      'Copia i file dell\'app nella cartella indicata da MINESYNC_DL sull\'hub: compaiono qui automaticamente.';
  @override
  String get noneMember => 'L\'app non è ancora stata caricata sull\'hub. Chiedi a un admin.';
  @override
  String get loadError => 'Impossibile leggere l\'elenco dei download';
}

final class _En implements DownloadStrings {
  const _En();
  @override
  String get pageTitle => 'Download';
  @override
  String get title => 'Download MineSync';
  @override
  String get lead =>
      'With Play the app downloads the latest version of the world from the hub, starts the '
      'server and saves the changes to the hub when it stops.';
  @override
  String get forThisPc => 'For this PC';
  @override
  String appFor(String os, String? version) => '${['MineSync', ?version].join(' ')} for $os';
  @override
  String osName(DlOs os) => switch (os) {
    DlOs.windows => 'Windows',
    DlOs.macos => 'macOS',
    DlOs.linux => 'Linux',
  };
  @override
  String osDetail(DlOs os) => switch (os) {
    DlOs.windows => 'Windows 10 and 11, 64 bit',
    DlOs.macos => 'macOS 12 or later',
    DlOs.linux => 'Any recent distribution',
  };
  @override
  String downloadFor(String os) => 'Download for $os';
  @override
  String get download => 'Download';
  @override
  String get signedSums => 'signed checksums';
  @override
  String get stepsTitle => 'Getting started';
  @override
  String get step1 => 'Install and open';
  @override
  String get step1Text => 'Run the downloaded file. On Linux make the AppImage executable.';
  @override
  String get step2 => 'Confirm the hub';
  @override
  String step2Text(String hub) => 'The app already suggests this hub ($hub). Press Connect.';
  @override
  String get step3 => 'Pick the server and press Play';
  @override
  String get step3Text =>
      'The app downloads the world, starts the server and shows the address to share with the other players.';
  @override
  String get allPlatforms => 'All platforms';
  @override
  String get integrity => 'Check integrity (SHA-256)';
  @override
  String get integrityHide => 'Hide SHA-256';
  @override
  String get copyHash => 'Copy SHA-256';
  @override
  String get phoneTitle => 'On a phone';
  @override
  String get phoneText =>
      'Servers, history and players can be followed from here. Playing and hosting require the '
      'app on a PC.';
  @override
  String get noneTitle => 'No downloads on this hub';
  @override
  String get noneAdmin =>
      'Copy the app files to the folder set by MINESYNC_DL on the hub: they appear here automatically.';
  @override
  String get noneMember => 'The app has not been uploaded to the hub yet. Ask an admin.';
  @override
  String get loadError => 'Unable to read the list of downloads';
}
