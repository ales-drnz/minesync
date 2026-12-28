// Texts of a server's History tab: list of generations, filters, differences,
// damaged files, restore and delete confirmations.
import 'package:ms_l10n/ms_l10n.dart';
import 'package:ms_protocol/ms_protocol.dart';

abstract final class HistoryStrings {
  static HistoryStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  // list
  String lead(String logical, String referenced);

  String get filterLabel;
  String get filterDamaged;
  List<String> rules(HistorySettings h);
  String retention(HistorySettings h);
  String get changeRules;
  String rowLabel(String n);
  String fileRestoreOf(String path, String gen);
  String damagedCount(int n, bool regions);
  String get sizeBar;
  String get zip;
  String zipOf(String n);
  String get restore;
  String restoreLabel(String n);
  String deleteLabel(String n);
  String showDiff(String n);
  String hideDiff(String n);
  String loadMore(int? remaining);
  String get emptyTitle;
  String get emptyText;

  // differences
  String diffLimit(int n);
  String get noneAdded;
  String get noneChanged;
  String get noneRemoved;
  String shownOf(String shown, String total);
  String get allShown;
  String damagedTitle(int n);
  String get damagedText;
  String get colFile;
  String get colChunks;
  String get colIntact;
  String get colAction;
  String chunksOf(String bad, String total);
  String sizeChange(String before, String after);
  String get noIntact;
  String get needsAdmin;
  String get restoreIntact;
  String restoreIntactLabel(String path, String gen);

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
}

final class _It implements HistoryStrings {
  const _It();
  @override
  String lead(String logical, String referenced) =>
      "$logical in totale, $referenced occupati sull'hub (i file identici sono salvati una sola volta)";
  @override
  String get filterLabel => 'Filtro';
  @override
  String get filterDamaged => 'Con problemi';
  @override
  List<String> rules(HistorySettings h) => [
    'sempre le ultime ${h.keepLast} versioni',
    if (h.keepHours > 0) 'tutte quelle delle ultime ${h.keepHours} ore',
    if (h.keepDays > 0) 'poi una al giorno per ${h.keepDays} giorni',
  ];
  @override
  String retention(HistorySettings h) =>
      'Conservazione: ${rules(h).join(', ')}. Le più vecchie vengono eliminate alla pulizia.';
  @override
  String get changeRules => 'Modifica le regole';
  @override
  String rowLabel(String n) => 'Versione $n';
  @override
  String fileRestoreOf(String path, String gen) => '$path da $gen';
  @override
  String damagedCount(int n, bool regions) => regions
      ? (n == 1 ? '1 region danneggiato' : '$n region danneggiati')
      : (n == 1 ? '1 file danneggiato' : '$n file danneggiati');
  @override
  String get sizeBar => 'Dimensione rispetto alla più grande';
  @override
  String get zip => 'Zip';
  @override
  String zipOf(String n) => 'Scarica lo zip di $n';
  @override
  String get restore => 'Ripristina';
  @override
  String restoreLabel(String n) => 'Ripristina $n';
  @override
  String deleteLabel(String n) => 'Elimina la versione $n';
  @override
  String showDiff(String n) => 'Mostra le differenze di $n';
  @override
  String hideDiff(String n) => 'Nascondi le differenze di $n';
  @override
  String loadMore(int? remaining) => remaining == null || remaining <= 0
      ? 'Carica le precedenti'
      : 'Carica le precedenti ($remaining)';
  @override
  String get emptyTitle => 'Nessuna versione';
  @override
  String get emptyText => "Il primo salvataggio dall'app crea la #1.";
  @override
  String diffLimit(int n) => 'fino a $n file per gruppo';
  @override
  String get noneAdded => 'Nessun file aggiunto';
  @override
  String get noneChanged => 'Nessun file modificato';
  @override
  String get noneRemoved => 'Nessun file rimosso';
  @override
  String shownOf(String shown, String total) => 'mostrati $shown di $total';
  @override
  String get allShown => 'tutti';
  @override
  String damagedTitle(int n) =>
      n == 1 ? '1 file danneggiato in questa versione' : '$n file danneggiati in questa versione';
  @override
  String get damagedText =>
      'Alcuni chunk non sono più leggibili. Si possono ripristinare solo questi file dall\'ultima versione in cui erano integri: il resto del mondo non cambia e viene creata una nuova versione.';
  @override
  String get colFile => 'File';
  @override
  String get colChunks => 'Chunk illeggibili';
  @override
  String get colIntact => 'Ultima integra';
  @override
  String get colAction => 'Azione';
  @override
  String chunksOf(String bad, String total) => '$bad su $total';
  @override
  String sizeChange(String before, String after) => 'da $before a $after';
  @override
  String get noIntact => 'nessuna';
  @override
  String get needsAdmin => 'richiede un admin';
  @override
  String get restoreIntact => 'Ripristina integro';
  @override
  String restoreIntactLabel(String path, String gen) => 'Ripristina $path da $gen';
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
}

final class _En implements HistoryStrings {
  const _En();
  @override
  String lead(String logical, String referenced) =>
      '$logical in total, $referenced used on the hub (identical files are stored once)';
  @override
  String get filterLabel => 'Filter';
  @override
  String get filterDamaged => 'With problems';
  @override
  List<String> rules(HistorySettings h) => [
    'always the last ${h.keepLast} versions',
    if (h.keepHours > 0) 'all those of the last ${h.keepHours} hours',
    if (h.keepDays > 0) 'then one a day for ${h.keepDays} days',
  ];
  @override
  String retention(HistorySettings h) =>
      'Retention: ${rules(h).join(', ')}. Older ones are deleted at cleanup.';
  @override
  String get changeRules => 'Change rules';
  @override
  String rowLabel(String n) => 'Version $n';
  @override
  String fileRestoreOf(String path, String gen) => '$path from $gen';
  @override
  String damagedCount(int n, bool regions) => regions
      ? (n == 1 ? '1 damaged region' : '$n damaged regions')
      : (n == 1 ? '1 damaged file' : '$n damaged files');
  @override
  String get sizeBar => 'Size compared with the largest';
  @override
  String get zip => 'Zip';
  @override
  String zipOf(String n) => 'Download the zip of $n';
  @override
  String get restore => 'Restore';
  @override
  String restoreLabel(String n) => 'Restore $n';
  @override
  String deleteLabel(String n) => 'Delete version $n';
  @override
  String showDiff(String n) => 'Show the changes of $n';
  @override
  String hideDiff(String n) => 'Hide the changes of $n';
  @override
  String loadMore(int? remaining) =>
      remaining == null || remaining <= 0 ? 'Load older' : 'Load older ($remaining)';
  @override
  String get emptyTitle => 'No versions yet';
  @override
  String get emptyText => 'The first save from the app creates #1.';
  @override
  String diffLimit(int n) => 'up to $n files per group';
  @override
  String get noneAdded => 'No file added';
  @override
  String get noneChanged => 'No file changed';
  @override
  String get noneRemoved => 'No file removed';
  @override
  String shownOf(String shown, String total) => 'showing $shown of $total';
  @override
  String get allShown => 'all';
  @override
  String damagedTitle(int n) =>
      n == 1 ? '1 damaged file in this version' : '$n damaged files in this version';
  @override
  String get damagedText =>
      'Some chunks are no longer readable. Only these files can be restored from the last version in which they were intact: the rest of the world does not change and a new version is created.';
  @override
  String get colFile => 'File';
  @override
  String get colChunks => 'Unreadable chunks';
  @override
  String get colIntact => 'Last intact';
  @override
  String get colAction => 'Action';
  @override
  String chunksOf(String bad, String total) => '$bad of $total';
  @override
  String sizeChange(String before, String after) => 'from $before to $after';
  @override
  String get noIntact => 'none';
  @override
  String get needsAdmin => 'requires an admin';
  @override
  String get restoreIntact => 'Restore intact';
  @override
  String restoreIntactLabel(String path, String gen) => 'Restore $path from $gen';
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
}
