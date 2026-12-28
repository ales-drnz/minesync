// Words for the state of a server: free, being played, only being saved to, not
// responding.
import 'lang.dart';

abstract final class LockStrings {
  static LockStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  String get free;
  String get playing;

  /// The lock is held only to upload from the app: nobody is playing.
  String get saving;
  String get stale;

  /// In place of the holder's name when it is whoever is looking.
  String get you;
}

final class _It implements LockStrings {
  const _It();
  @override
  String get free => 'Libero';
  @override
  String get playing => 'In gioco';
  @override
  String get saving => 'Salvataggio';
  @override
  String get stale => 'Non risponde';
  @override
  String get you => 'tu';
}

final class _En implements LockStrings {
  const _En();
  @override
  String get free => 'Free';
  @override
  String get playing => 'Playing';
  @override
  String get saving => 'Saving';
  @override
  String get stale => 'Not responding';
  @override
  String get you => 'you';
}
