// Texts of a server's History tab: list of generations, filters, differences,
// damaged files, restore and delete confirmations.
import 'package:ms_l10n/ms_l10n.dart';
import 'package:ms_protocol/ms_protocol.dart';

/// The short phrases of the rules as one sentence.
String _sentence(List<String> parts) {
  final t = parts.join(', ');
  return '${t[0].toUpperCase()}${t.substring(1)}.';
}

abstract final class HistoryStrings {
  static HistoryStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  // list

  String get filterLabel;
  List<String> rules(HistorySettings h);
  String retention(HistorySettings h);
  String get changeRules;
  String zipOf(String n);
  String deleteLabel(String n);
  String get emptyTitle;
  String get emptyText;

  // differences
  String shownOf(String shown, String total);
  String damagedTitle(int n);
  String get damagedText;
  String sizeChange(String before, String after);
  String get needsAdmin;

  // confirmations and results
  String deleteTitle(String gen);
  String get irreversible;
  String get deleteBody1;
  String deleteBody2(String who);
  String deleteConfirm(String gen);
  String deleted(String gen);
  String freedText(String size);
  String get restoreFileTitle;
  String restoreFileBody(String from, String head, String next);
  String get restoreFileConfirm;
  String fileRestored(String path);
  String newGen(String gen);

  String lead(String versions, String logical, String referenced);
  String range(String versions, String from, String to);
  String get retentionTitle;
  String get hubRules;
  String ownRules(String server, HistorySettings hub);
  String get adminChanges;
  String detailLabel(String n);
  String get newerVersion;
  String get olderVersion;
  String content(String size, String files, int parent);
  String fileFrom(String path, int from);
  String older(int? remaining);
  String get noFiles;
  String damagedState(String? bad, String? total, String? intact);
  String restoreFileLabel(String path);
  String restoreVersion(String n);
  String get delete;
}

final class _It implements HistoryStrings {
  const _It();
  @override
  String get filterLabel => 'Filtro';
  @override
  List<String> rules(HistorySettings h) => [
    'sempre le ultime ${h.keepLast} versioni',
    if (h.keepHours > 0) 'tutte quelle delle ultime ${h.keepHours} ore',
    if (h.keepDays > 0) 'poi una al giorno per ${h.keepDays} giorni',
  ];
  @override
  String retention(HistorySettings h) =>
      '${_sentence(rules(h))} Le più vecchie vengono eliminate alla pulizia.';
  @override
  String get changeRules => 'Modifica le regole';
  @override
  String zipOf(String n) => 'Scarica lo zip di $n';
  @override
  String deleteLabel(String n) => 'Elimina la versione $n';
  @override
  String get emptyTitle => 'Nessuna versione';
  @override
  String get emptyText => "Il primo salvataggio dall'app crea la #1.";
  @override
  String shownOf(String shown, String total) => 'Mostrati $shown file su $total';
  @override
  String damagedTitle(int n) =>
      n == 1 ? '1 file danneggiato in questa versione' : '$n file danneggiati in questa versione';
  @override
  String get damagedText =>
      'Alcuni chunk non sono più leggibili. Si possono ripristinare solo questi file dall\'ultima versione in cui erano integri: il resto del mondo non cambia e viene creata una nuova versione.';
  @override
  String sizeChange(String before, String after) => 'da $before a $after';
  @override
  String get needsAdmin => 'Richiede un admin';
  @override
  String deleteTitle(String gen) => 'Eliminare $gen?';
  @override
  String get irreversible => 'Irreversibile';
  @override
  String get deleteBody1 => 'La versione ';
  @override
  String deleteBody2(String who) =>
      ' di $who viene rimossa dalla storia. I file condivisi con altre versioni restano; si liberano circa ';
  @override
  String deleteConfirm(String gen) => 'Elimina $gen';
  @override
  String deleted(String gen) => '$gen eliminata';
  @override
  String freedText(String size) => 'Liberati $size';
  @override
  String get restoreFileTitle => 'Ripristinare il file integro?';
  @override
  String restoreFileBody(String from, String head, String next) =>
      'Viene creata la versione $next: uguale alla $head, con solo questo file ripreso dalla $from. Il resto del mondo non cambia.';
  @override
  String get restoreFileConfirm => 'Ripristina il file';
  @override
  String fileRestored(String path) => '$path ripristinato';
  @override
  String newGen(String gen) => 'Nuova versione $gen';
  @override
  String lead(String versions, String logical, String referenced) =>
      "$versions, $logical in totale, $referenced occupati sull'hub: i file identici sono salvati una sola volta.";
  @override
  String range(String versions, String from, String to) => '$versions, dalla $from alla $to';
  @override
  String get retentionTitle => 'Conservazione';
  @override
  String get hubRules => "Sono le regole dell'hub, uguali per tutti i server.";
  @override
  String ownRules(String server, HistorySettings hub) =>
      "Regole proprie di $server. Quelle dell'hub: ${hub.keepLast} versioni, ${hub.keepHours} ore, ${hub.keepDays} giorni.";
  @override
  String get adminChanges => 'Regole e pulizia sono gestite dagli admin.';
  @override
  String detailLabel(String n) => 'Versione $n';
  @override
  String get newerVersion => 'Versione successiva';
  @override
  String get olderVersion => 'Versione precedente';
  @override
  String content(String size, String files, int parent) =>
      '$size in $files, ${parent > 0 ? 'a partire dalla #$parent' : 'prima versione'}';
  @override
  String fileFrom(String path, int from) => '$path ripreso dalla #$from';
  @override
  String older(int? remaining) =>
      'Mostra le precedenti${(remaining ?? 0) > 0 ? ' ($remaining)' : ''}';
  @override
  String get noFiles => 'Nessun file';
  @override
  String damagedState(String? bad, String? total, String? intact) => [
    if (bad != null) '$bad${total == null ? '' : ' su $total'} chunk illeggibili',
    intact == null ? 'nessuna versione integra' : 'ultima integra: $intact',
  ].join(', ');
  @override
  String restoreFileLabel(String path) => 'Ripristina $path';
  @override
  String restoreVersion(String n) => 'Ripristina $n…';
  @override
  String get delete => 'Elimina…';
}

final class _En implements HistoryStrings {
  const _En();
  @override
  String get filterLabel => 'Filter';
  @override
  List<String> rules(HistorySettings h) => [
    'always the last ${h.keepLast} versions',
    if (h.keepHours > 0) 'all those of the last ${h.keepHours} hours',
    if (h.keepDays > 0) 'then one a day for ${h.keepDays} days',
  ];
  @override
  String retention(HistorySettings h) =>
      '${_sentence(rules(h))} Older ones are deleted at cleanup.';
  @override
  String get changeRules => 'Change rules';
  @override
  String zipOf(String n) => 'Download the zip of $n';
  @override
  String deleteLabel(String n) => 'Delete version $n';
  @override
  String get emptyTitle => 'No versions yet';
  @override
  String get emptyText => 'The first save from the app creates #1.';
  @override
  String shownOf(String shown, String total) => 'Showing $shown of $total files';
  @override
  String damagedTitle(int n) =>
      n == 1 ? '1 damaged file in this version' : '$n damaged files in this version';
  @override
  String get damagedText =>
      'Some chunks are no longer readable. Only these files can be restored from the last version in which they were intact: the rest of the world does not change and a new version is created.';
  @override
  String sizeChange(String before, String after) => 'from $before to $after';
  @override
  String get needsAdmin => 'Requires an admin';
  @override
  String deleteTitle(String gen) => 'Delete $gen?';
  @override
  String get irreversible => 'Irreversible';
  @override
  String get deleteBody1 => 'Version ';
  @override
  String deleteBody2(String who) =>
      ' by $who is removed from the history. Files shared with other versions stay; this frees about ';
  @override
  String deleteConfirm(String gen) => 'Delete $gen';
  @override
  String deleted(String gen) => '$gen deleted';
  @override
  String freedText(String size) => '$size freed';
  @override
  String get restoreFileTitle => 'Restore the intact file?';
  @override
  String restoreFileBody(String from, String head, String next) =>
      'Version $next is created: the same as $head, with only this file taken from $from. The rest of the world does not change.';
  @override
  String get restoreFileConfirm => 'Restore the file';
  @override
  String fileRestored(String path) => '$path restored';
  @override
  String newGen(String gen) => 'New version $gen';
  @override
  String lead(String versions, String logical, String referenced) =>
      '$versions, $logical in total, $referenced used on the hub: identical files are stored once.';
  @override
  String range(String versions, String from, String to) => '$versions, from $from to $to';
  @override
  String get retentionTitle => 'Retention';
  @override
  String get hubRules => "These are the hub's rules, the same for every server.";
  @override
  String ownRules(String server, HistorySettings hub) =>
      "$server has its own rules. The hub's: ${hub.keepLast} versions, ${hub.keepHours} hours, ${hub.keepDays} days.";
  @override
  String get adminChanges => 'Rules and cleanup are managed by admins.';
  @override
  String detailLabel(String n) => 'Version $n';
  @override
  String get newerVersion => 'Newer version';
  @override
  String get olderVersion => 'Older version';
  @override
  String content(String size, String files, int parent) =>
      '$size in $files, ${parent > 0 ? 'based on #$parent' : 'first version'}';
  @override
  String fileFrom(String path, int from) => '$path taken from #$from';
  @override
  String older(int? remaining) => 'Show older${(remaining ?? 0) > 0 ? ' ($remaining)' : ''}';
  @override
  String get noFiles => 'No files';
  @override
  String damagedState(String? bad, String? total, String? intact) => [
    if (bad != null) '$bad${total == null ? '' : ' of $total'} chunks unreadable',
    intact == null ? 'no intact version' : 'last intact: $intact',
  ].join(', ');
  @override
  String restoreFileLabel(String path) => 'Restore $path';
  @override
  String restoreVersion(String n) => 'Restore $n…';
  @override
  String get delete => 'Delete…';
}
