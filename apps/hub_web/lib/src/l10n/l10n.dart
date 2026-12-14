// Web UI texts in Italian and English, split by area like the desktop app: each
// area is an abstract class with the two implementations, so a language missing
// a text does not compile. For a new area: a file <area>_strings.dart, a field
// below, an export.
import 'package:flutter/widgets.dart';
import 'package:ms_l10n/ms_l10n.dart';

import 'admin_strings.dart';
import 'common_strings.dart';
import 'download_strings.dart';
import 'event_strings.dart';
import 'format_strings.dart';
import 'overview_strings.dart';
import 'pack_strings.dart';
import 'server_strings.dart';
import 'shell_strings.dart';

export 'package:ms_l10n/ms_l10n.dart' show Lang, Strings;
export 'admin_strings.dart';
export 'common_strings.dart';
export 'download_strings.dart';
export 'event_strings.dart';
export 'format_strings.dart';
export 'overview_strings.dart';
export 'pack_strings.dart';
export 'server_strings.dart';
export 'shell_strings.dart';

/// All the web UI texts in one language.
final class WebStrings {
  WebStrings(this.lang)
    : sync = Strings.of(lang),
      common = CommonStrings.of(lang),
      fmt = FormatStrings.of(lang),
      shell = ShellStrings.of(lang),
      events = EventStrings.of(lang),
      overview = OverviewStrings.of(lang),
      download = DownloadStrings.of(lang),
      server = ServerStrings.of(lang),
      admin = AdminStrings.of(lang),
      pack = PackStrings.of(lang);

  final Lang lang;

  /// Texts shared with the app and CLI (ms_l10n).
  final Strings sync;

  /// Hub errors, common actions.
  final CommonStrings common;

  /// Sizes, durations, dates.
  final FormatStrings fmt;
  final ShellStrings shell;

  /// Hub events (Activity, History).
  final EventStrings events;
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
