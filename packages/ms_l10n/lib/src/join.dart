// How to join a server that is open, and who is on it.
import 'lang.dart';

abstract final class JoinStrings {
  static JoinStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  String get title;

  /// The fixed address, by name.
  String get address;
  String get addressNote;
  String get directIp;

  /// Beside an address that comes first.
  String get directIpNote;

  // --- players ---
  String get online;

  /// How many are online, out of [max] if it is known.
  String count(int online, int? max);

  /// What a screen reader says for [count].
  String countLabel(int online, int? max);
  String get host;

  /// How long a player has been online.
  String since(String duration);
}

final class _It implements JoinStrings {
  const _It();
  @override
  String get title => 'Come entrare';
  @override
  String get address => 'Indirizzo';
  @override
  String get addressNote => 'Uguale per tutti, anche quando cambia chi ospita';
  @override
  String get directIp => 'IP diretto';
  @override
  String get directIpNote => 'Se l\'indirizzo non funziona';
  @override
  String get online => 'Online';
  @override
  String count(int online, int? max) => max == null ? '$online' : '$online / $max';
  @override
  String countLabel(int online, int? max) =>
      max == null ? '$online online' : '$online online su $max';
  @override
  String get host => 'host';
  @override
  String since(String duration) => 'da $duration';
}

final class _En implements JoinStrings {
  const _En();
  @override
  String get title => 'How to join';
  @override
  String get address => 'Address';
  @override
  String get addressNote => 'The same for everyone, even when the host changes';
  @override
  String get directIp => 'Direct IP';
  @override
  String get directIpNote => 'If the address does not work';
  @override
  String get online => 'Online';
  @override
  String count(int online, int? max) => max == null ? '$online' : '$online / $max';
  @override
  String countLabel(int online, int? max) =>
      max == null ? '$online online' : '$online online of $max';
  @override
  String get host => 'host';
  @override
  String since(String duration) => 'for $duration';
}
