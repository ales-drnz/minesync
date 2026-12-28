/// Texts that the desktop app and the web hub both show, on top of those of
/// `ms_l10n.dart`: state of a server, activity, versions, cleanup, port test,
/// errors of the hub, words of the buttons.
library;

import 'ms_l10n.dart';
import 'src/actions.dart';
import 'src/cleanup.dart';
import 'src/errors.dart';
import 'src/events.dart';
import 'src/join.dart';
import 'src/link.dart';
import 'src/lock.dart';
import 'src/port.dart';
import 'src/takeover.dart';
import 'src/versions.dart';
import 'src/world.dart';

export 'ms_l10n.dart';
export 'src/actions.dart';
export 'src/cleanup.dart';
export 'src/errors.dart';
export 'src/events.dart';
export 'src/join.dart';
export 'src/link.dart';
export 'src/lock.dart';
export 'src/port.dart';
export 'src/takeover.dart';
export 'src/versions.dart';
export 'src/world.dart';

/// The shared texts in one language. Each app extends it with its own areas.
base class UiStrings {
  UiStrings(this.lang)
    : sync = Strings.of(lang),
      fmt = FormatStrings.of(lang),
      actions = ActionStrings.of(lang),
      errors = ErrorStrings.of(lang),
      lock = LockStrings.of(lang),
      takeover = TakeoverStrings.of(lang),
      join = JoinStrings.of(lang),
      port = PortStrings.of(lang),
      link = LinkStrings.of(lang),
      world = WorldStrings.of(lang),
      events = EventStrings.of(lang),
      versions = VersionStrings.of(lang),
      cleanup = CleanupStrings.of(lang);

  final Lang lang;

  /// Errors of the sync and texts of the CLI.
  final Strings sync;

  /// Sizes, durations, dates.
  final FormatStrings fmt;
  final ActionStrings actions;

  /// Errors of the hub.
  final ErrorStrings errors;

  /// State of a server.
  final LockStrings lock;

  /// Forcing and releasing a server.
  final TakeoverStrings takeover;

  /// Addresses and players of an open server.
  final JoinStrings join;

  /// Port test.
  final PortStrings port;

  /// Connection to the hub.
  final LinkStrings link;

  /// Minecraft version, loader, mods.
  final WorldStrings world;

  /// Activity.
  final EventStrings events;

  /// History of a server.
  final VersionStrings versions;

  /// Cleanup of the old versions.
  final CleanupStrings cleanup;
}
