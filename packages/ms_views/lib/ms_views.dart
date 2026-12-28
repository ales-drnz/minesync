/// Pieces about a server, shared by the desktop app and the web hub.
///
/// Put a [ViewsScope] above the `Navigator` of the app: it gives the texts and
/// the time. The pieces take models of `ms_protocol` or plain values and give
/// back callbacks: they keep no state and ask the hub nothing. What says "for 34
/// min" is right when it is built, so a page is inside a `Ticking` of `ms_ui`.
library;

export 'package:ms_protocol/shared.dart' show defaultGamePort;

export 'src/activity.dart';
export 'src/cleanup.dart';
export 'src/hero.dart';
export 'src/hub_link.dart';
export 'src/join.dart';
export 'src/lock.dart' hide LockWords;
export 'src/mod_row.dart';
export 'src/scope.dart' hide ViewsContext;
export 'src/slab.dart';
export 'src/takeover.dart';
export 'src/versions.dart';
export 'src/world.dart';
