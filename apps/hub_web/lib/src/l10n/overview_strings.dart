// Texts of the page of the servers: disk of the hub, figures, no servers, «New
// server» dialog.
import 'package:ms_l10n/ms_l10n.dart';

abstract final class OverviewStrings {
  static OverviewStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  String get title;
  String get newServer;

  /// [full] when saves are refused already, not only soon.
  String diskTitle({required bool full});
  String diskText(String free, String total, String pct, String minFree, {required bool full});
  String get diskMemberNote;
  String get diskAction;

  String get statsLabel;
  String get statServers;
  String get statOpen;
  String get statPlayers;
  String statDisk(String free, String total);
  String get statDiskBar;
  String diskFreeOf(String free, String total);

  String online(int n);
  String lastSave(String ago);

  String get emptyTitle;
  String get emptyAdmin;
  String get emptyMember;

  String get nsTitle;
  String get nsName;
  String get nsNameHint;
  String nsCounter(int n, int max);
  String get nsType;
  String get nsMinecraftHint;
  String get nsGenericHint;
  String get nsAfter;
  String get nsCreate;
  String get nsNameRequired;
  String nsCreated(String name);
}

final class _It implements OverviewStrings {
  const _It();
  @override
  String get title => 'Server';
  @override
  String get newServer => 'Nuovo server';
  @override
  String diskTitle({required bool full}) => 'Disco dell\'hub ${full ? '' : 'quasi '}pieno';
  @override
  String diskText(String free, String total, String pct, String minFree, {required bool full}) =>
      'Liberi $free su $total ($pct). ${full ? 'I salvataggi vengono rifiutati finché non sono '
                'liberi almeno $minFree.' : 'Sotto $minFree i salvataggi vengono rifiutati.'}';
  @override
  String get diskMemberNote => 'Le regole di pulizia sono gestite dagli admin.';
  @override
  String get diskAction => 'Storia e disco';
  @override
  String get statsLabel => 'Riepilogo dell\'hub';
  @override
  String get statServers => 'Server';
  @override
  String get statOpen => 'Aperti ora';
  @override
  String get statPlayers => 'Giocatori ora';
  @override
  String statDisk(String free, String total) => 'Disco dell\'hub, ${diskFreeOf(free, total)}';
  @override
  String get statDiskBar => 'Disco dell\'hub usato';
  @override
  String diskFreeOf(String free, String total) => 'liberi $free su $total';
  @override
  String online(int n) => '$n online';
  @override
  String lastSave(String ago) => ', ultimo salvataggio $ago';
  @override
  String get emptyTitle => 'Ancora nessun server';
  @override
  String get emptyAdmin =>
      'Crea il primo server. Il mondo arriva qui alla prima apertura dall\'app.';
  @override
  String get emptyMember => 'I server creati dagli admin compaiono qui.';
  @override
  String get nsTitle => 'Nuovo server';
  @override
  String get nsName => 'Nome';
  @override
  String get nsNameHint => 'Visibile a tutti, nell\'app e qui. Modificabile in seguito.';
  @override
  String nsCounter(int n, int max) => '$n/$max';
  @override
  String get nsType => 'Tipo';
  @override
  String get nsMinecraftHint => 'Esclude log, cache e file di sessione di Minecraft.';
  @override
  String get nsGenericHint => 'Sincronizza qualsiasi cartella, senza esclusioni di Minecraft.';
  @override
  String get nsAfter => 'Il mondo arriva con il primo salvataggio dall\'app.';
  @override
  String get nsCreate => 'Crea';
  @override
  String get nsNameRequired => 'Scrivi un nome';
  @override
  String nsCreated(String name) => 'Server $name creato';
}

final class _En implements OverviewStrings {
  const _En();
  @override
  String get title => 'Servers';
  @override
  String get newServer => 'New server';
  @override
  String diskTitle({required bool full}) => 'Hub disk ${full ? '' : 'nearly '}full';
  @override
  String diskText(String free, String total, String pct, String minFree, {required bool full}) =>
      '$free free of $total ($pct). ${full ? 'Saves are refused until at least $minFree is '
                'free.' : 'Below $minFree saves are refused.'}';
  @override
  String get diskMemberNote => 'Cleanup rules are managed by admins.';
  @override
  String get diskAction => 'History and disk';
  @override
  String get statsLabel => 'Hub summary';
  @override
  String get statServers => 'Servers';
  @override
  String get statOpen => 'Open now';
  @override
  String get statPlayers => 'Players now';
  @override
  String statDisk(String free, String total) => 'Hub disk, ${diskFreeOf(free, total)}';
  @override
  String get statDiskBar => 'Hub disk used';
  @override
  String diskFreeOf(String free, String total) => '$free free of $total';
  @override
  String online(int n) => '$n online';
  @override
  String lastSave(String ago) => ', last save $ago';
  @override
  String get emptyTitle => 'No servers yet';
  @override
  String get emptyAdmin =>
      'Create the first server. The world arrives here the first time it is opened from the app.';
  @override
  String get emptyMember => 'Servers created by admins appear here.';
  @override
  String get nsTitle => 'New server';
  @override
  String get nsName => 'Name';
  @override
  String get nsNameHint => 'Visible to everyone, in the app and here. Can be changed later.';
  @override
  String nsCounter(int n, int max) => '$n/$max';
  @override
  String get nsType => 'Type';
  @override
  String get nsMinecraftHint => 'Leaves out Minecraft logs, caches and session files.';
  @override
  String get nsGenericHint => 'Syncs any folder, without the Minecraft exclusions.';
  @override
  String get nsAfter => 'The world arrives with the first save from the app.';
  @override
  String get nsCreate => 'Create';
  @override
  String get nsNameRequired => 'Type a name';
  @override
  String nsCreated(String name) => 'Server $name created';
}
