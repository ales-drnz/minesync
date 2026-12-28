// Web UI texts in Italian and English, split by area like the desktop app: each
// area is an abstract class with the two implementations, so a language missing
// a text does not compile. For a new area: a file <area>_strings.dart, a field
// below, an export.
import 'package:flutter/widgets.dart';
import 'package:ms_l10n/ui.dart';

import 'admin_strings.dart';
import 'download_strings.dart';
import 'overview_strings.dart';
import 'pack_strings.dart';
import 'server_strings.dart';
import 'shell_strings.dart';

export 'package:ms_l10n/ui.dart';
export 'admin_strings.dart';
export 'download_strings.dart';
export 'overview_strings.dart';
export 'pack_strings.dart';
export 'server_strings.dart';
export 'shell_strings.dart';

/// All the web UI texts in one language: those shared with the app
/// ([UiStrings]) and its own.
final class WebStrings extends UiStrings {
  WebStrings(super.lang)
    : shell = ShellStrings.of(lang),
      overview = OverviewStrings.of(lang),
      download = DownloadStrings.of(lang),
      server = ServerStrings.of(lang),
      admin = AdminStrings.of(lang),
      pack = PackStrings.of(lang);

  final ShellStrings shell;
  final OverviewStrings overview;
  final DownloadStrings download;
  final ServerStrings server;
  final AdminStrings admin;

  /// Pack for players (Mods tab).
  final PackStrings pack;
}

/// Provides the texts to the widgets.
class WebStringsScope extends InheritedWidget {
  const WebStringsScope({super.key, required this.strings, required super.child});

  final WebStrings strings;

  static WebStrings of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WebStringsScope>()!.strings;

  @override
  bool updateShouldNotify(WebStringsScope old) => old.strings.lang != strings.lang;
}

extension WebStringsContext on BuildContext {
  /// The texts in the current language.
  WebStrings get s => WebStringsScope.of(this);
}
