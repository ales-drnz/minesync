// App texts in Italian and English, split by area: each area is an abstract
// class with the two implementations, so a language missing a text does not
// compile. Areas are added below.
import 'package:flutter/widgets.dart';
import 'package:ms_l10n/ui.dart';

import 'dialogs_strings.dart';
import 'first_run_strings.dart';
import 'history_strings.dart';
import 'home_strings.dart';
import 'modpack_strings.dart';
import 'new_server_strings.dart';
import 'pack_browser_strings.dart';
import 'server_strings.dart';
import 'session_dialogs_strings.dart';
import 'session_strings.dart';
import 'settings_strings.dart';
import 'shell_strings.dart';

export 'package:ms_l10n/ui.dart';
export 'dialogs_strings.dart';
export 'first_run_strings.dart';
export 'history_strings.dart';
export 'home_strings.dart';
export 'modpack_strings.dart';
export 'new_server_strings.dart';
export 'pack_browser_strings.dart';
export 'server_strings.dart';
export 'session_dialogs_strings.dart';
export 'session_strings.dart';
export 'settings_strings.dart';
export 'shell_strings.dart';

/// All the app's texts in one language: those shared with the web hub
/// ([UiStrings]) and its own.
final class AppStrings extends UiStrings {
  AppStrings(super.lang)
    : shell = ShellStrings.of(lang),
      firstRun = FirstRunStrings.of(lang),
      home = HomeStrings.of(lang),
      server = ServerStrings.of(lang),
      history = HistoryStrings.of(lang),
      session = SessionStrings.of(lang),
      settings = SettingsStrings.of(lang),
      sessionDialogs = SessionDialogsStrings.of(lang),
      dialogs = DialogsStrings.of(lang),
      modpack = ModpackStrings.of(lang),
      newServer = NewServerStrings.of(lang),
      packBrowser = PackBrowserStrings.of(lang);

  final ShellStrings shell;
  final FirstRunStrings firstRun;
  final HomeStrings home;

  /// Server detail.
  final ServerStrings server;
  final HistoryStrings history;

  final SessionStrings session;
  final SettingsStrings settings;

  /// Dialogs of a session, from the start to the end.
  final SessionDialogsStrings sessionDialogs;
  final DialogsStrings dialogs;

  /// Mods tab, modpack dialogs and the players' package.
  final ModpackStrings modpack;

  /// «New server» wizard.
  final NewServerStrings newServer;

  /// Modrinth modpack catalog in the «New server» wizard.
  final PackBrowserStrings packBrowser;
}

/// Provides the texts to the widgets.
class AppStringsScope extends InheritedWidget {
  const AppStringsScope({super.key, required this.strings, required super.child});

  final AppStrings strings;

  static AppStrings of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppStringsScope>()!.strings;

  @override
  bool updateShouldNotify(AppStringsScope old) => old.strings.lang != strings.lang;
}

extension AppStringsContext on BuildContext {
  /// The app's texts in the current language.
  AppStrings get s => AppStringsScope.of(this);
}
