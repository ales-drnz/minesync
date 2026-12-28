// Words for the versions of a world: title, filters, differences, restore.
import 'package:ms_protocol/ms_protocol.dart';

import 'format.dart';
import 'lang.dart';
import 'strings.dart';

abstract final class VersionStrings {
  const VersionStrings();

  static VersionStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  /// Title of a version: the message of whoever saved it, or what it is. The
  /// messages the hub writes for its restores (`restore of generation 3`) are
  /// for its logs: the kind says the same in the right language.
  String title(GenerationSummary g) => switch (g.kind) {
    GenerationKind.restore =>
      g.message.isEmpty || g.message.startsWith('restore of ') ? _restoreTitle(g) : g.message,
    _ when g.message.isNotEmpty => _sync.autoMessage(g.message) ?? g.message,
    GenerationKind.autosave => autosave,
    GenerationKind.push => _save,
  };

  /// Whether the search [query] finds [g]: by number (`41` or `#41`), author,
  /// or message as shown and as written.
  bool matches(GenerationSummary g, String query) {
    final q = query.trim().toLowerCase();
    return q.isEmpty ||
        '${g.n}' == (q.startsWith('#') ? q.substring(1) : q) ||
        [g.author, g.message, title(g)].any((t) => t.toLowerCase().contains(q));
  }

  String _restoreTitle(GenerationSummary g);
  String get _save;
  Strings get _sync;

  String get autosave;
  String count(int n);
  String files(int n);

  /// Label of the version the world is at.
  String get current;

  /// What a version is, under its title: size and files changed by it.
  String filesChanged(int n);

  /// [regions] when every one is a part of the map.
  String damaged(int n, {bool regions = false});

  // --- list ---
  String get searchLabel;
  String get searchHint;
  String get filterAll;
  String get filterSaves;
  String get filterRestores;
  String get filterProblems;
  String get older;
  String listLabel(String server);

  // --- differences ---
  /// [parent] is the version compared with, 0 for the empty world.
  String diffWith(int parent);
  String get diffError;
  String get added;
  String get changed;
  String get removed;

  // --- restore ---
  String restoreTitle(int n);

  /// What restoring [g] does, with the world at version [head]. [when] says
  /// when [g] was saved (`FormatStrings.when`).
  Rich restoreBody(GenerationSummary g, {required int head, required String when});
  String get nextPlayer;
  String startsFrom(int n);

  /// Someone is playing, or [uploading], so nothing can be restored.
  String get restoreBlockedTitle;
  String restoreBlocked(String who, String server, {bool uploading = false});
  String restoreConfirm(int next);
  String restored(int from, int to);
}

final class _It extends VersionStrings {
  const _It();
  @override
  Strings get _sync => Strings.of(Lang.it);
  FormatStrings get _fmt => FormatStrings.of(Lang.it);
  @override
  String get autosave => 'Salvataggio automatico';
  @override
  String get _save => 'Salvataggio';
  @override
  String _restoreTitle(GenerationSummary g) => g.restoredPath == null
      ? 'Ripristino della versione ${g.restoredFrom ?? '?'}'
      : 'Ripristino di un file dalla versione ${g.restoredFrom ?? '?'}';
  @override
  String count(int n) => n == 1 ? '1 versione' : '${_fmt.number(n)} versioni';
  @override
  String files(int n) => '${_fmt.number(n)} file';
  @override
  String get current => 'Attuale';
  @override
  String filesChanged(int n) => switch (n) {
    0 => 'nessun cambiamento',
    1 => '1 file cambiato',
    _ => '${_fmt.number(n)} file cambiati',
  };
  @override
  String damaged(int n, {bool regions = false}) => regions
      ? (n == 1 ? '1 regione danneggiata' : '$n regioni danneggiate')
      : (n == 1 ? '1 file danneggiato' : '$n file danneggiati');
  @override
  String get searchLabel => 'Cerca nella storia';
  @override
  String get searchHint => 'Cerca per autore, messaggio o #';
  @override
  String get filterAll => 'Tutte';
  @override
  String get filterSaves => 'Salvataggi';
  @override
  String get filterRestores => 'Ripristini';
  @override
  String get filterProblems => 'Con problemi';
  @override
  String get older => 'Mostra le precedenti';
  @override
  String listLabel(String server) => 'Versioni di $server';
  @override
  String diffWith(int parent) =>
      parent == 0 ? 'Differenze con il mondo vuoto' : 'Differenze con la #$parent';
  @override
  String get diffError => 'Impossibile leggere le differenze';
  @override
  String get added => 'Aggiunti';
  @override
  String get changed => 'Modificati';
  @override
  String get removed => 'Rimossi';
  @override
  String restoreTitle(int n) => 'Ripristinare la #$n?';
  @override
  Rich restoreBody(GenerationSummary g, {required int head, required String when}) => [
    ('Lo stato di ', false),
    ('#${g.n}', true),
    (' (${g.author}, $when) diventa la nuova versione ', false),
    ('#${head + 1}', true),
    ('. ', false),
    ('Nessuna versione va persa', true),
    (
      head > g.n + 1
          ? ': dalla #${g.n + 1} alla #$head restano nella storia.'
          : ': la #$head resta nella storia.',
      false,
    ),
  ];
  @override
  String get nextPlayer => 'Chi gioca dopo';
  @override
  String startsFrom(int n) => 'riparte da #$n';
  @override
  String get restoreBlockedTitle => 'Operazione non disponibile';
  @override
  String restoreBlocked(String who, String server, {bool uploading = false}) =>
      '$who sta ${uploading ? 'caricando $server' : 'giocando su $server'}. Il ripristino è possibile quando il server è libero.';
  @override
  String restoreConfirm(int next) => 'Ripristina come #$next';
  @override
  String restored(int from, int to) => '#$from ripristinata come #$to';
}

final class _En extends VersionStrings {
  const _En();
  @override
  Strings get _sync => Strings.of(Lang.en);
  FormatStrings get _fmt => FormatStrings.of(Lang.en);
  @override
  String get autosave => 'Autosave';
  @override
  String get _save => 'Save';
  @override
  String _restoreTitle(GenerationSummary g) => g.restoredPath == null
      ? 'Restore of version ${g.restoredFrom ?? '?'}'
      : 'Restore of a file from version ${g.restoredFrom ?? '?'}';
  @override
  String count(int n) => n == 1 ? '1 version' : '${_fmt.number(n)} versions';
  @override
  String files(int n) => n == 1 ? '1 file' : '${_fmt.number(n)} files';
  @override
  String get current => 'Current';
  @override
  String filesChanged(int n) => switch (n) {
    0 => 'no changes',
    1 => '1 file changed',
    _ => '${_fmt.number(n)} files changed',
  };
  @override
  String damaged(int n, {bool regions = false}) => regions
      ? (n == 1 ? '1 damaged region' : '$n damaged regions')
      : (n == 1 ? '1 damaged file' : '$n damaged files');
  @override
  String get searchLabel => 'Search the history';
  @override
  String get searchHint => 'Search by author, message or #';
  @override
  String get filterAll => 'All';
  @override
  String get filterSaves => 'Saves';
  @override
  String get filterRestores => 'Restores';
  @override
  String get filterProblems => 'With problems';
  @override
  String get older => 'Show older';
  @override
  String listLabel(String server) => '$server versions';
  @override
  String diffWith(int parent) =>
      parent == 0 ? 'Differences from the empty world' : 'Differences from #$parent';
  @override
  String get diffError => 'Unable to read the differences';
  @override
  String get added => 'Added';
  @override
  String get changed => 'Changed';
  @override
  String get removed => 'Removed';
  @override
  String restoreTitle(int n) => 'Restore #$n?';
  @override
  Rich restoreBody(GenerationSummary g, {required int head, required String when}) => [
    ('The state of ', false),
    ('#${g.n}', true),
    (' (${g.author}, $when) becomes the new version ', false),
    ('#${head + 1}', true),
    ('. ', false),
    ('No version is lost', true),
    (
      head > g.n + 1
          ? ': #${g.n + 1} to #$head stay in the history.'
          : ': #$head stays in the history.',
      false,
    ),
  ];
  @override
  String get nextPlayer => 'Whoever plays next';
  @override
  String startsFrom(int n) => 'starts from #$n';
  @override
  String get restoreBlockedTitle => 'Not available now';
  @override
  String restoreBlocked(String who, String server, {bool uploading = false}) =>
      '$who is ${uploading ? 'uploading $server' : 'playing on $server'}. Restoring is possible when the server is free.';
  @override
  String restoreConfirm(int next) => 'Restore as #$next';
  @override
  String restored(int from, int to) => '#$from restored as #$to';
}
