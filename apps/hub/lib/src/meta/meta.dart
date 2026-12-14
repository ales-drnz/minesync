// Hub extras about the world: HEAD data (world, players, mods, icons) and
// sessions/statistics, with their routes under /api/v1. It plugs into the
// server through [WorldExtras.handle] and into the space summaries through
// [WorldExtras.chip] and [WorldExtras.lastSession].
import 'dart:convert';
import 'dart:io';

import 'package:ms_protocol/ms_protocol.dart';

import '../events.dart';
import '../members.dart';
import '../store.dart';
import 'sessions.dart';
import 'world.dart';

export 'sessions.dart' show SessionRecorder;
export 'world.dart' show Icon, WorldMeta;

/// World, players, mods, icons, sessions and statistics of the spaces.
final class WorldExtras {
  WorldExtras(
    this._store,
    EventLog events, {
    int Function()? sessionsKept,
    void Function(String)? log,
  }) : world = WorldMeta(_store, log: log),
       sessions = SessionRecorder(
         _store,
         events,
         sessionsKept: sessionsKept ?? () => defaultSessionsKept(_store),
         log: log,
       ),
       _events = events;

  final HubStore _store;
  final EventLog _events;
  final WorldMeta world;
  final SessionRecorder sessions;

  /// `stats.sessionsKept` from the settings, 40 if the section is missing.
  static int defaultSessionsKept(HubStore store) {
    final v = store.settings.section('stats')['sessionsKept'];
    return v is int && v > 0 ? v : 40;
  }

  Future<void> open() async {
    await sessions.open();
    _events.live.where((e) => e.type == EventType.spaceDelete && e.space != null).listen((e) {
      world.forget(e.space!).ignore();
    });
    // new version: the summary is computed right away, not on first read
    _events.live
        .where((e) => (e.type == EventType.push || e.type == EventType.restore) && e.space != null)
        .listen((e) => world.warm(e.space!));
  }

  Future<void> close() async {
    await world.close();
    await sessions.close();
  }

  /// The HEAD's [WorldChip] for `SpaceSummary.world` (null until computed:
  /// the computation starts in the background).
  WorldChip? chip(String space, String digest) => world.chip(space, digest);

  /// True if the summary of [digest] is still being computed.
  bool pending(String space, String digest) => world.pending(space, digest);

  /// For `SpaceSummary.lastSession`.
  SessionRecord? lastSession(String space) => sessions.lastSession(space);

  /// Handles the extras' routes; false if [segs] (the path after /api/v1)
  /// is not theirs.
  Future<bool> handle(HttpRequest req, Identity who, bool admin, List<String> segs) async {
    if (req.method != 'GET' || segs.length < 3 || segs[0] != 'spaces') return false;
    final id = segs[1];
    switch (segs.sublist(2)) {
      case ['world']:
        await _json(req, (await world.world(id)).toJson());
      case ['players']:
        await _json(req, (await world.players(id)).toJson());
      case ['mods']:
        await _json(req, (await world.mods(id)).toJson());
      case ['stats']:
        _store.details(id); // not_found if the space does not exist
        await _json(req, sessions.stats(id).toJson());
      case ['icon']:
        await _png(req, await world.icon(id), 'no server icon');
      case ['mods', final file, 'icon']:
        await _png(req, await world.modIcon(id, file), 'no icon for this mod');
      default:
        return false;
    }
    return true;
  }

  static Future<void> _json(HttpRequest req, Object? body) async {
    final res = req.response
      ..statusCode = 200
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await res.close();
  }

  static Future<void> _png(HttpRequest req, Icon? icon, String missing) async {
    if (icon == null) throw ApiError(ErrorCode.notFound, missing);
    final res = req.response;
    final etag = '"${icon.etag}"';
    res.headers
      ..set(HttpHeaders.cacheControlHeader, 'private, max-age=86400')
      ..set(HttpHeaders.etagHeader, etag);
    final inm = req.headers.value(HttpHeaders.ifNoneMatchHeader);
    if (inm != null && inm.split(',').map((s) => s.trim()).contains(etag)) {
      res.statusCode = HttpStatus.notModified;
      return res.close();
    }
    res
      ..statusCode = 200
      ..headers.contentType = ContentType('image', 'png')
      ..contentLength = icon.bytes.length
      ..add(icon.bytes);
    await res.close();
  }
}
