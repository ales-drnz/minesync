// Words of the buttons and short notices that every screen uses.
import 'lang.dart';

abstract final class ActionStrings {
  static ActionStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  String get cancel;
  String get close;
  String get save;
  String get copy;

  /// Notice after a copy.
  String get copied;
  String get copyAddress;
  String get copyDirectIp;
  String get retry;
  String get loading;

  /// Starts a server from the app.
  String get play;

  /// «To confirm, type `name` below».
  String get typeBefore;
  String get typeAfter;
}

final class _It implements ActionStrings {
  const _It();
  @override
  String get cancel => 'Annulla';
  @override
  String get close => 'Chiudi';
  @override
  String get save => 'Salva';
  @override
  String get copy => 'Copia';
  @override
  String get copied => 'Copiato negli appunti';
  @override
  String get copyAddress => 'Copia indirizzo';
  @override
  String get copyDirectIp => 'Copia IP diretto';
  @override
  String get retry => 'Riprova';
  @override
  String get loading => 'Caricamento…';
  @override
  String get play => 'Gioca';
  @override
  String get typeBefore => 'Per confermare scrivi ';
  @override
  String get typeAfter => ' qui sotto';
}

final class _En implements ActionStrings {
  const _En();
  @override
  String get cancel => 'Cancel';
  @override
  String get close => 'Close';
  @override
  String get save => 'Save';
  @override
  String get copy => 'Copy';
  @override
  String get copied => 'Copied to the clipboard';
  @override
  String get copyAddress => 'Copy address';
  @override
  String get copyDirectIp => 'Copy direct IP';
  @override
  String get retry => 'Try again';
  @override
  String get loading => 'Loading…';
  @override
  String get play => 'Play';
  @override
  String get typeBefore => 'To confirm, type ';
  @override
  String get typeAfter => ' below';
}
