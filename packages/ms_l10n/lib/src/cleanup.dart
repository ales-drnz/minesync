// Cleanup of the old versions: words, confirmation and limits. The forms differ
// (every server or one, from the app or from the web hub), these do not.
import 'lang.dart';

/// How many versions to keep: the limits the hub accepts.
abstract final class CleanupKeep {
  static const min = 1;
  static const max = 10000;

  /// Proposed at first.
  static const preset = 20;

  /// The number typed in [text], or null if it is not one the hub accepts.
  static int? parse(String text) {
    final n = int.tryParse(text.trim());
    return n == null || n < min || n > max ? null : n;
  }
}

abstract final class CleanupStrings {
  static CleanupStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  /// Label of the number of versions to keep.
  String get keepLabel;

  /// Before and after the field of the number.
  String get keepBefore;
  String get keepAfter;
  String get keepInvalid;

  // --- preview ---
  String wouldFree(int versions, String size);
  String get nothing;
  String get freed;

  /// The server does not follow the rules of the hub.
  String get ownRules;

  // --- confirmation ---
  /// [server] null for every server.
  String confirmTitle(String? server);
  String confirmBody(
    String? server, {
    required int keep,
    required int versions,
    required String size,
  });
  String get forever;
  String get run;

  // --- result ---
  String done(int versions, String size);
  String get failed;
}

final class _It implements CleanupStrings {
  const _It();
  @override
  String get keepLabel => 'Versioni da mantenere';
  @override
  String get keepBefore => 'Mantieni le ultime';
  @override
  String get keepAfter => 'versioni';
  @override
  String get keepInvalid => 'Inserisci un numero da ${CleanupKeep.min} a ${CleanupKeep.max}';
  @override
  String wouldFree(int versions, String size) =>
      'eliminerebbe ${versions == 1 ? '1 versione' : '$versions versioni'} e libererebbe circa $size';
  @override
  String get nothing => 'Nessuna versione da eliminare con questa scelta.';
  @override
  String get freed => 'Spazio liberato';
  @override
  String get ownRules => 'regole proprie';
  @override
  String confirmTitle(String? server) =>
      server == null ? 'Pulire tutti i server?' : 'Pulire $server?';
  @override
  String confirmBody(
    String? server, {
    required int keep,
    required int versions,
    required String size,
  }) =>
      '${server == null ? 'Su ogni server' : 'Su $server'} '
      '${keep == 1 ? 'resta solo l\'ultima versione' : 'restano le ultime $keep versioni'}: '
      '${versions == 1 ? 'se ne elimina 1' : 'se ne eliminano $versions'} e si liberano circa '
      '$size. Operazione irreversibile.';
  @override
  String get forever =>
      'Le versioni eliminate non si possono più ripristinare. La pulizia è possibile anche mentre '
      'qualcuno gioca.';
  @override
  String get run => 'Pulisci ora';
  @override
  String done(int versions, String size) =>
      'Pulizia completata: ${versions == 1 ? '1 versione eliminata' : '$versions versioni eliminate'}, '
      '$size liberati';
  @override
  String get failed => 'Pulizia non riuscita';
}

final class _En implements CleanupStrings {
  const _En();
  @override
  String get keepLabel => 'Versions to keep';
  @override
  String get keepBefore => 'Keep the last';
  @override
  String get keepAfter => 'versions';
  @override
  String get keepInvalid => 'Enter a number from ${CleanupKeep.min} to ${CleanupKeep.max}';
  @override
  String wouldFree(int versions, String size) =>
      'would delete ${versions == 1 ? '1 version' : '$versions versions'} and free about $size';
  @override
  String get nothing => 'No versions to delete with this choice.';
  @override
  String get freed => 'Space freed';
  @override
  String get ownRules => 'own rules';
  @override
  String confirmTitle(String? server) =>
      server == null ? 'Clean up every server?' : 'Clean up $server?';
  @override
  String confirmBody(
    String? server, {
    required int keep,
    required int versions,
    required String size,
  }) =>
      '${server ?? 'Every server'} keeps '
      '${keep == 1 ? 'only its last version' : 'its last $keep versions'}: '
      '${versions == 1 ? '1 is deleted' : '$versions are deleted'} and about $size is freed. This '
      'cannot be undone.';
  @override
  String get forever =>
      'Deleted versions can no longer be restored. Cleanup can run while someone is playing.';
  @override
  String get run => 'Clean up now';
  @override
  String done(int versions, String size) =>
      'Cleanup complete: ${versions == 1 ? '1 version deleted' : '$versions versions deleted'}, '
      '$size freed';
  @override
  String get failed => 'Cleanup failed';
}
