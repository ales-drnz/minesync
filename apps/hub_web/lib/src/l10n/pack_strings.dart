// Texts of the «Players pack» card in a server's Mods tab: .mrpack
// and mods-only download, instructions for the app, Prism and the official
// launcher, vanilla server, mods to download by hand, side of each mod.
import 'package:ms_l10n/ms_l10n.dart';

abstract final class PackStrings {
  const PackStrings();

  static PackStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  String get title;
  String intro(String server, String loader, String mc, int mods);
  String modsZip(String size);
  String get withApp;
  String get recommended;
  String withAppText(String server);
  String get prism1;
  String get prism2;
  String prism3(String address);
  String official1(String loader, String mc);
  String get official2;
  String get official3;
  String get youLaunchText;
  String vanillaText(String mc, String address);
  String get notManagedText;
  String missingTitle(int n);
  String missingText(String names);
  String openPage(String name);
  String get loadError;
  String get optional;

  String updated(int n);
  String mrpack(String size);
  String get prismTitle;
  String get officialTitle;
  String get notManagedTitle;
  String get vanillaTitle;
}

final class _It extends PackStrings {
  const _It();

  @override
  String get title => 'Pacchetto per i giocatori';
  @override
  String intro(String server, String loader, String mc, int mods) =>
      'Per entrare in $server servono $loader per Minecraft $mc e ${mods == 1 ? 'la mod' : 'le $mods mod'} lato giocatore.';
  @override
  String modsZip(String size) => 'Scarica le mod (.zip, $size)';
  @override
  String get withApp => 'Con l\'app MineSync';
  @override
  String get recommended => 'Consigliato';
  @override
  String withAppText(String server) =>
      "Apri $server nell'app, poi Mod e Pacchetto per i giocatori: Prism o il launcher ufficiale vengono preparati con un clic. L'app segnala ogni nuova versione.";
  @override
  String get prism1 => 'Scarica il file .mrpack.';
  @override
  String get prism2 => 'In Prism scegli Aggiungi istanza, poi Importa, e seleziona il file.';
  @override
  String prism3(String address) => 'Avvia l\'istanza ed entra su $address.';
  @override
  String official1(String loader, String mc) => 'Installa $loader per Minecraft $mc dal suo sito.';
  @override
  String get official2 => 'Scarica le mod (.zip) e mettile nella cartella mods.';
  @override
  String get official3 => 'Avvia il profilo del loader ed entra.';
  @override
  String get youLaunchText =>
      'Minecraft si avvia dal launcher con il proprio account Microsoft. L\'hub e l\'app MineSync preparano solo la versione giusta.';
  @override
  String vanillaText(String mc, String address) =>
      'Nessuna mod da installare: apri $mc da qualsiasi launcher ed entra su $address.';
  @override
  String get notManagedText =>
      'Le mod di questo server non sono ancora gestite dall\'app. Un admin deve aprire la scheda Mod nell\'app MineSync e applicare una volta.';
  @override
  String missingTitle(int n) => n == 1 ? '1 mod non è nel file' : '$n mod non sono nel file';
  @override
  String missingText(String names) =>
      '$names: l\'autore non consente il download da altre app. Scaricala dalla sua pagina e copiala nella cartella mods.';
  @override
  String openPage(String name) => 'Pagina di $name';
  @override
  String get loadError => 'Impossibile leggere il pacchetto.';
  @override
  String get optional => 'facoltativa';
  @override
  String updated(int n) => 'Aggiornato alla versione $n.';
  @override
  String mrpack(String size) => 'Scarica il .mrpack ($size)';
  @override
  String get prismTitle => 'Prism Launcher';
  @override
  String get officialTitle => 'Launcher ufficiale';
  @override
  String get notManagedTitle => 'Nessun pacchetto da scaricare';
  @override
  String get vanillaTitle => 'Server vanilla';
}

final class _En extends PackStrings {
  const _En();

  @override
  String get title => 'Players pack';
  @override
  String intro(String server, String loader, String mc, int mods) =>
      'Joining $server requires $loader for Minecraft $mc and ${mods == 1 ? 'the player-side mod' : 'the $mods player-side mods'}.';
  @override
  String modsZip(String size) => 'Download the mods (.zip, $size)';
  @override
  String get withApp => 'With the MineSync app';
  @override
  String get recommended => 'Recommended';
  @override
  String withAppText(String server) =>
      'Open $server in the app, then Mods and Players pack: Prism or the official launcher is set up in one click. The app reports every new version.';
  @override
  String get prism1 => 'Download the .mrpack file.';
  @override
  String get prism2 => 'In Prism choose Add instance, then Import, and pick the file.';
  @override
  String prism3(String address) => 'Start the instance and join $address.';
  @override
  String official1(String loader, String mc) =>
      'Install $loader for Minecraft $mc from its website.';
  @override
  String get official2 => 'Download the mods (.zip) and put them in the mods folder.';
  @override
  String get official3 => 'Start the loader profile and join.';
  @override
  String get youLaunchText =>
      'Minecraft is started from the launcher with your own Microsoft account. The hub and the MineSync app only prepare the right version.';
  @override
  String vanillaText(String mc, String address) =>
      'Nothing to install: open $mc from any launcher and join $address.';
  @override
  String get notManagedText =>
      'The mods of this server are not managed by the app yet. An admin needs to open the Mods tab in the MineSync app and apply once.';
  @override
  String missingTitle(int n) => n == 1 ? '1 mod is not in the file' : '$n mods are not in the file';
  @override
  String missingText(String names) =>
      '$names: the author does not allow downloads from other apps. Download it from its page and copy it to the mods folder.';
  @override
  String openPage(String name) => '$name page';
  @override
  String get loadError => 'Unable to read the pack.';
  @override
  String get optional => 'optional';
  @override
  String updated(int n) => 'Up to date with version $n.';
  @override
  String mrpack(String size) => 'Download the .mrpack ($size)';
  @override
  String get prismTitle => 'Prism Launcher';
  @override
  String get officialTitle => 'Official launcher';
  @override
  String get notManagedTitle => 'No pack to download';
  @override
  String get vanillaTitle => 'Vanilla server';
}
