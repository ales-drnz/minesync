/// Names that the clients, the hub and its web UI all use, defined once.
///
/// A library of its own: a file that imports it next to
/// `package:ms_protocol/ms_protocol.dart` says which of these it needs.
library;

import 'src/models.dart' show HubEvent;

/// Port of a Minecraft server when nobody says another one.
const defaultGamePort = 25565;

/// Name of the pack file at the server root (docs/design/modpack.md).
const packFileName = 'minesync-pack.json';

/// A page of `GET /events`.
final class EventPage {
  const EventPage({required this.events, this.last = 0, this.oldest, this.more = false});

  factory EventPage.fromJson(Object? j) {
    if (j is! Map<String, Object?>) throw const FormatException('events: expected an object');
    final list = j['events'];
    if (list is! List<Object?>) throw const FormatException('events: expected a list');
    return EventPage(
      events: [for (final e in list) HubEvent.fromJson(e)],
      last: j['last'] is int ? j['last']! as int : 0,
      oldest: j['oldest'] is int ? j['oldest']! as int : null,
      more: j['more'] == true,
    );
  }

  /// With `after` oldest first; with `before` most recent first.
  final List<HubEvent> events;

  /// Last seq published by the hub.
  final int last;

  /// Oldest seq still on disk.
  final int? oldest;

  /// With `before`: there are even older events.
  final bool more;
}
