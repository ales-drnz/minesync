// Hub interface for the web UI: the whole API v1 contract the browser needs
// (protocol.md, "Endpoints" and "Hub web, Admin area and extras endpoints").
// Pages only talk to HubApi; in the browser that is HttpHubApi, in tests an
// in-memory fake with sample data.
import 'package:ms_protocol/ms_protocol.dart';

import 'pack_file.dart';

export 'pack_file.dart';

/// The hub does not respond (network, ZeroTier off, hub stopped).
final class HubOffline implements Exception {
  const HubOffline(this.reason);
  final String reason;

  @override
  String toString() => 'HubOffline: $reason';
}

/// A page of events (`GET /events?after=…` or `?before=…`).
final class EventPage {
  const EventPage({required this.events, this.last = 0, this.oldest, this.more = false});

  /// With `after` oldest first; with `before` newest first (like the hub).
  final List<HubEvent> events;

  /// Last seq published by the hub.
  final int last;

  /// Oldest seq still on disk.
  final int? oldest;

  /// With `before`: there are even older events.
  final bool more;

  factory EventPage.fromJson(Object? j) {
    if (j is! Map<String, Object?>) throw const FormatException('events: atteso un oggetto');
    final list = j['events'];
    if (list is! List<Object?>) throw const FormatException('events: attesa una lista');
    return EventPage(
      events: [for (final e in list) HubEvent.fromJson(e)],
      last: j['last'] is int ? j['last']! as int : 0,
      oldest: j['oldest'] is int ? j['oldest']! as int : null,
      more: j['more'] == true,
    );
  }
}

/// Edit of a space (`PATCH /spaces/{id}`, admin): only the fields present
/// change.
final class SpacePatch {
  const SpacePatch({this.name, this.exclusions, this.overrides});

  final String? name;

  /// The space's own exclusions (replace the previous ones).
  final List<String>? exclusions;

  /// Per-section overrides (`sessions`, `history`, `protection`); `{}` for a
  /// section = inherit.
  final Map<String, Object?>? overrides;

  Map<String, Object?> toJson() => {
    'name': ?name,
    'exclusions': ?exclusions,
    'overrides': ?overrides,
  };
}

/// Deletion of a generation: how many and how many bytes freed.
typedef GenerationDeleted = ({int deleted, int bytes});

/// The hub as seen by the web UI. Every method throws [ApiError] (ms_protocol
/// codes) if the hub answers with an error and [HubOffline] if it does not
/// answer.
abstract interface class HubApi {
  // --- hub and spaces -----------------------------------------------------

  /// `GET /hub`: name, version, disk, who is calling. 401 `unauthenticated` =
  /// the device is not in the network.
  Future<HubInfo> hub();

  Future<List<SpaceSummary>> spaces();

  /// `POST /spaces` (admin).
  Future<SpaceDetails> createSpace(String name, Profile profile);

  Future<SpaceDetails> space(String id);

  /// `PATCH /spaces/{id}` (admin): rename, exclusions, overrides.
  Future<SpaceDetails> updateSpace(String id, SpacePatch patch);

  /// `DELETE /spaces/{id}` (admin; refused while a lock is live).
  Future<void> deleteSpace(String id);

  // --- HEAD metadata ------------------------------------------------------

  Future<WorldInfo> world(String id);

  /// The HEAD's `server-icon.png` (404 if absent).
  Uri iconUrl(String id);

  Future<PlayerList> players(String id);
  Future<ModList> mods(String id);

  /// Icon of a jar (404 if absent).
  Uri modIconUrl(String id, String file);

  Future<SpaceStats> stats(String id);

  // --- pack for players -----------------------------------------------------

  /// `GET /spaces/{id}/pack`: the HEAD's pack (`available: false` without
  /// minesync-pack.json, e.g. a vanilla server).
  Future<ClientPack> pack(String id);

  /// `/spaces/{id}/pack.mrpack`: downloaded through a link.
  Uri packUrl(String id);

  /// `/spaces/{id}/pack-mods.zip`: only the mods for players.
  Uri packModsUrl(String id);

  /// The HEAD's minesync-pack.json (manifest + blobs), for each mod's side;
  /// null if absent or unreadable.
  Future<PackFile?> packFile(String id);

  // --- history ------------------------------------------------------------

  /// Newest first; [before] for the following pages.
  Future<List<GenerationSummary>> generations(String id, {int? before, int? limit});

  /// Generation [n] with its manifest, or the HEAD if null.
  Future<Generation> generation(String id, {int? n});

  Future<GenerationChanges> diff(String id, int n, {int? limit});

  /// ZIP of generation [n] (or of the HEAD): downloaded through a link.
  Uri zipUrl(String id, {int? n});

  /// Bytes that would be freed by deleting [n] (admin).
  Future<int> freed(String id, int n);

  /// Deletes a non-HEAD generation (admin, irreversible).
  Future<GenerationDeleted> deleteGeneration(String id, int n);

  /// New HEAD identical to generation [n] (admin).
  Future<GenerationSummary> restore(String id, int n, {String message = ''});

  /// Restores a single file (admin).
  Future<GenerationSummary> restoreFile(String id, RestoreFileRequest request);

  // --- lock ---------------------------------------------------------------

  /// Forced release of someone else's lock (admin): with [expect] only if the
  /// lock is still the one shown in the confirmation (409 `locked` otherwise).
  Future<void> forceReleaseLock(String id, {LockHolder? expect});

  /// Reruns the port test (409 `not_locked`, `feature_off`, 429).
  Future<PortCheck> portCheck(String id);

  // --- cleanup and space --------------------------------------------------

  /// Cleanup preview for [space] or the whole hub (admin): with a manual
  /// [keep], with [history] draft rules, with neither the saved rules.
  Future<GcPreview> gcPreview({String? space, int? keep, HistorySettings? history});

  /// Cleanup now (admin).
  Future<GcReport> gc({String? space, int? keep});

  Future<HubUsage> usage();

  /// Tries a path against the exclusions (admin).
  Future<ExclusionTest> testExclusion({
    required String path,
    Profile? profile,
    String? spaceId,
    List<String>? patterns,
  });

  // --- members, system, settings (admin) ----------------------------------

  Future<MemberList> members();
  Future<MemberInfo> setRole(String memberId, MemberRole role);

  /// Rereads the members from ZTNET right away ("check now").
  Future<ZtnetStatus> refreshMembers();

  Future<SystemInfo> system();
  Future<HubSettings> settings();

  /// `PATCH /settings/{section}` with only the changed fields.
  Future<HubSettings> patchSettings(String section, Map<String, Object?> fields);

  // --- Telegram (admin) ---------------------------------------------------

  Future<TelegramStatus> telegram();
  Future<TelegramStatus> patchTelegram(TelegramPatch patch);

  /// Test message; the values passed are tried without saving them.
  Future<TelegramTestResult> testTelegram({
    String? token,
    String? chat,
    String? language,
    String? spaceId,
    String? topic,
  });

  /// Chats seen by the bot ("Find chats").
  Future<List<TelegramChat>> findTelegramChats({String? token});

  // --- download -----------------------------------------------------------

  Future<DlListing> downloads();

  /// `/dl/<file>`, outside /api/v1.
  Uri downloadUrl(String file);

  // --- events -------------------------------------------------------------

  /// `GET /events`: with [after] the new ones oldest first, with [before] the
  /// previous ones newest first. [space] and [types] filter.
  Future<EventPage> events({
    int? after,
    int? before,
    int? limit,
    String? space,
    List<String>? types,
  });

  /// Live events (SSE). Never ends by itself: it reconnects and resumes after
  /// the last seq seen. Connection errors arrive as stream errors (the stream
  /// stays open); cancel to close.
  Stream<HubEvent> eventStream({int? after});
}
