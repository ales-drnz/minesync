// Texts of a server's history: version list, detail and restore.
import 'package:ms_l10n/ms_l10n.dart';

abstract final class HistoryStrings {
  static HistoryStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  String get filterLabel;
  String get loading;
  String get noMatch;
  String get empty;
  String get emptyText;
  String get loadError;

  String get detailTitle;
  String get prev;
  String get next;

  /// How much there is in a version and the one it comes from, 0 for none.
  String about(String size, String files, int parent);

  /// Parts of a damaged region that cannot be read.
  String chunks(int bad, int total);
  String andMore(int n);
  String get noFiles;
  String restoreButton(int n);
  String get restoreFailed;
}

final class _It implements HistoryStrings {
  const _It();
  @override
  String get filterLabel => 'Mostra';
  @override
  String get loading => 'Caricamento della storia…';
  @override
  String get noMatch => 'Nessuna versione corrisponde.';
  @override
  String get empty => 'Ancora nessuna versione';
  @override
  String get emptyText => 'Il primo salvataggio dall\'app crea la #1.';
  @override
  String get loadError => 'Impossibile leggere la storia dall\'hub';

  @override
  String get detailTitle => 'Versione';
  @override
  String get prev => 'Versione precedente';
  @override
  String get next => 'Versione successiva';
  @override
  String about(String size, String files, int parent) =>
      '$size in $files, ${parent > 0 ? 'parte dalla #$parent' : 'prima versione'}';
  @override
  String chunks(int bad, int total) =>
      bad == 1 ? '1 chunk su $total non si legge' : '$bad chunk su $total non si leggono';
  @override
  String andMore(int n) => n == 1 ? 'e un altro file' : 'e altri $n file';
  @override
  String get noFiles => 'Nessun file.';
  @override
  String restoreButton(int n) => 'Ripristina #$n…';
  @override
  String get restoreFailed => 'Ripristino non riuscito';
}

final class _En implements HistoryStrings {
  const _En();
  @override
  String get filterLabel => 'Show';
  @override
  String get loading => 'Loading history…';
  @override
  String get noMatch => 'No version matches.';
  @override
  String get empty => 'No versions yet';
  @override
  String get emptyText => 'The first save from the app creates #1.';
  @override
  String get loadError => 'Unable to read the history from the hub';

  @override
  String get detailTitle => 'Version';
  @override
  String get prev => 'Previous version';
  @override
  String get next => 'Next version';
  @override
  String about(String size, String files, int parent) =>
      '$size in $files, ${parent > 0 ? 'based on #$parent' : 'first version'}';
  @override
  String chunks(int bad, int total) =>
      bad == 1 ? '1 of $total chunks is unreadable' : '$bad of $total chunks are unreadable';
  @override
  String andMore(int n) => n == 1 ? 'and 1 more file' : 'and $n more files';
  @override
  String get noFiles => 'No files.';
  @override
  String restoreButton(int n) => 'Restore #$n…';
  @override
  String get restoreFailed => 'Restore failed';
}
