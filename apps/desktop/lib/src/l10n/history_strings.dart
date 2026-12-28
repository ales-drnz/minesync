// Texts of a server's history: version list, detail with the differences,
// and restore.
import 'package:ms_l10n/ms_l10n.dart';

abstract final class HistoryStrings {
  static HistoryStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  String title(String name);
  String get intro;
  String get versions;
  String get filterLabel;
  String get showOlder;
  String get loading;
  String get noMatch;
  String get empty;
  String get loadError;

  String get detailTitle;
  String get prev;
  String get prevTip;
  String get next;
  String get nextTip;
  String fromN(int n);
  String get firstVersion;
  String andMore(int n);
  String get noFiles;
  String restoreQuestion(String name);
  String restoreButton(int n);

  String lockFree(String name);
  String get restoreFailed;
}

final class _It implements HistoryStrings {
  const _It();
  @override
  String title(String name) => 'Storia di $name';
  @override
  String get intro => 'Puoi tornare a qualsiasi versione senza perdere le altre.';
  @override
  String get versions => 'Versioni';
  @override
  String get filterLabel => 'Mostra';
  @override
  String get showOlder => 'Mostra le più vecchie';
  @override
  String get loading => 'Caricamento della storia…';
  @override
  String get noMatch => 'Nessuna versione corrisponde.';
  @override
  String get empty => 'Ancora nessuna versione.';
  @override
  String get loadError => 'Impossibile leggere la storia dall\'hub.';

  @override
  String get detailTitle => 'Versione';
  @override
  String get prev => 'Versione precedente';
  @override
  String get prevTip => 'Precedente';
  @override
  String get next => 'Versione successiva';
  @override
  String get nextTip => 'Successiva';
  @override
  String fromN(int n) => 'parte da #$n';
  @override
  String get firstVersion => 'prima versione';
  @override
  String andMore(int n) => n == 1 ? 'e un altro file' : 'e altri $n file';
  @override
  String get noFiles => 'Nessun file.';
  @override
  String restoreQuestion(String name) => 'Riportare $name a questa versione?';
  @override
  String restoreButton(int n) => 'Ripristina #$n…';

  @override
  String lockFree(String name) => 'Possibile solo quando nessuno gioca. Ora $name è libero.';
  @override
  String get restoreFailed => 'Ripristino non riuscito';
}

final class _En implements HistoryStrings {
  const _En();
  @override
  String title(String name) => '$name history';
  @override
  String get intro => 'Go back to any version without losing the others.';
  @override
  String get versions => 'Versions';
  @override
  String get filterLabel => 'Show';
  @override
  String get showOlder => 'Show older';
  @override
  String get loading => 'Loading history…';
  @override
  String get noMatch => 'No version matches.';
  @override
  String get empty => 'No versions yet.';
  @override
  String get loadError => 'Unable to read the history from the hub.';

  @override
  String get detailTitle => 'Version';
  @override
  String get prev => 'Previous version';
  @override
  String get prevTip => 'Previous';
  @override
  String get next => 'Next version';
  @override
  String get nextTip => 'Next';
  @override
  String fromN(int n) => 'based on #$n';
  @override
  String get firstVersion => 'first version';
  @override
  String andMore(int n) => n == 1 ? 'and 1 more file' : 'and $n more files';
  @override
  String get noFiles => 'No files.';
  @override
  String restoreQuestion(String name) => 'Restore $name to this version?';
  @override
  String restoreButton(int n) => 'Restore #$n…';

  @override
  String lockFree(String name) => 'Only possible when nobody is playing. $name is free now.';
  @override
  String get restoreFailed => 'Restore failed';
}
