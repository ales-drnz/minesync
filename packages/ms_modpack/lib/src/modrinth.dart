// Client of the Modrinth API v2 (https://docs.modrinth.com/api/): search,
// projects, versions filtered by game version and loader, jar recognition
// by hash and updates. Descriptive User-Agent as Modrinth asks, rate limits
// respected (X-Ratelimit-*, 429 with wait), small response cache. The
// transport is injected: a fake in tests, never the real network.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ms_protocol/ms_protocol.dart' show Loader;

import 'http.dart';
import 'modrinth_models.dart';
import 'pack.dart';

/// Address of the production API.
final Uri modrinthApi = Uri.parse('https://api.modrinth.com/v2/');

/// Page of the MineSync project, for the User-Agent (Modrinth asks for a
/// contact for apps).
const String minesyncHomepage = 'https://github.com/ales-drnz/minesync';

/// `minesync/<version> (+<homepage>)`.
String modrinthUserAgent(String version, {String homepage = minesyncHomepage}) =>
    'minesync/$version (+$homepage)';

/// Search ordering.
enum MrSearchIndex { relevance, downloads, follows, newest, updated }

/// Hash algorithm for file recognition.
enum MrHash { sha1, sha512 }

/// Modrinth error: non-2xx response or invalid body.
final class ModrinthException implements Exception {
  const ModrinthException(this.status, this.message, {this.error});

  /// HTTP status (0 if the response could not be read).
  final int status;
  final String message;

  /// `error` field of the Modrinth response, if present.
  final String? error;

  bool get notFound => status == 404;

  @override
  String toString() => 'ModrinthException($status${error == null ? '' : ' $error'}): $message';
}

/// Modrinth does not respond (network, DNS, timeout, repeated 5xx): the UI
/// shows «Modrinth not responding» and retries later.
final class ModrinthUnavailable implements Exception {
  const ModrinthUnavailable(this.cause);
  final Object cause;
  @override
  String toString() => 'ModrinthUnavailable: $cause';
}

/// Rate limit state read from the last response.
final class RateLimit {
  const RateLimit({required this.limit, required this.remaining, required this.resetMs});

  final int limit;
  final int remaining;

  /// When it resets (ms since the epoch, client clock).
  final int resetMs;
}

/// A cached response.
final class CachedBody {
  const CachedBody(this.body, this.expiresAtMs);
  final Uint8List body;
  final int expiresAtMs;
}

/// Response cache, by key (method, URL, body).
abstract interface class ResponseCache {
  Future<CachedBody?> get(String key);
  Future<void> put(String key, CachedBody value);
}

/// In-memory cache, LRU with at most [maxEntries] entries.
final class MemoryCache implements ResponseCache {
  MemoryCache({this.maxEntries = 256});

  final int maxEntries;
  final _m = <String, CachedBody>{};

  @override
  Future<CachedBody?> get(String key) async {
    final v = _m.remove(key);
    if (v != null) _m[key] = v;
    return v;
  }

  @override
  Future<void> put(String key, CachedBody value) async {
    _m.remove(key);
    _m[key] = value;
    while (_m.length > maxEntries) {
      _m.remove(_m.keys.first);
    }
  }
}

/// Loader names as Modrinth uses them.
String mrLoader(Loader l) => switch (l) {
  Loader.neoforge => 'neoforge',
  Loader.forge => 'forge',
  Loader.fabric => 'fabric',
  Loader.quilt => 'quilt',
  Loader.paper => 'paper',
  Loader.vanilla => 'minecraft',
};

/// Modrinth loaders that a mod can have to run on [l]: Quilt also loads
/// Fabric mods.
List<String> compatibleLoaders(Loader l) => switch (l) {
  Loader.quilt => const ['quilt', 'fabric'],
  _ => [mrLoader(l)],
};

/// The client.
final class ModrinthClient {
  ModrinthClient({
    required HttpTransport transport,
    required this.userAgent,
    Uri? base,
    ResponseCache? cache,
    this.cacheTtl = const Duration(minutes: 10),
    this.hashCacheTtl = const Duration(hours: 24),
    this.maxRetries = 3,
    this.maxWait = const Duration(seconds: 60),
    Future<void> Function(Duration)? sleep,
    int Function()? nowMs,
  }) : _t = transport,
       base = base ?? modrinthApi,
       _cache = cache ?? MemoryCache(),
       _sleep = sleep ?? ((d) => Future<void>.delayed(d)),
       _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch) {
    if (userAgent.trim().isEmpty) throw ArgumentError('empty userAgent');
  }

  final HttpTransport _t;
  final String userAgent;
  final Uri base;
  final ResponseCache _cache;

  /// Cache validity of searches, projects and versions.
  final Duration cacheTtl;

  /// Cache validity of hash recognition (a hash does not change
  /// version).
  final Duration hashCacheTtl;
  final int maxRetries;

  /// Maximum wait after a 429 or an exhausted limit.
  final Duration maxWait;
  final Future<void> Function(Duration) _sleep;
  final int Function() _now;

  RateLimit? _rate;

  /// The limits from the last response, if Modrinth sent them.
  RateLimit? get rateLimit => _rate;

  // ---------------------------------------------------------------- API

  /// Searches projects. [loader] filters by category (Quilt includes Fabric),
  /// [side] by where they must work (`client`: client_side required or
  /// optional; `server`: server_side; `both`: both).
  Future<MrSearchResult> search({
    String query = '',
    String projectType = 'mod',
    String? gameVersion,
    Loader? loader,
    Iterable<String> categories = const [],
    PackSide? side,
    MrSearchIndex index = MrSearchIndex.relevance,
    int offset = 0,
    int limit = 20,
  }) async {
    if (limit < 1 || limit > 100) throw ArgumentError.value(limit, 'limit', '1…100');
    final facets = searchFacets(
      projectType: projectType,
      gameVersion: gameVersion,
      loader: loader,
      categories: categories,
      side: side,
    );
    final j = await _get('search', {
      if (query.isNotEmpty) 'query': query,
      'facets': jsonEncode(facets),
      'index': index.name,
      'offset': '$offset',
      'limit': '$limit',
    });
    return _decode(() => MrSearchResult.fromJson(j));
  }

  /// A project by id or slug.
  Future<MrProject> project(String idOrSlug) async {
    final j = await _get('project/${Uri.encodeComponent(idOrSlug)}');
    return _decode(() => MrProject.fromJson(j));
  }

  /// Several projects in one request (those that do not exist are missing).
  Future<List<MrProject>> projects(Iterable<String> ids) async {
    final l = ids.toSet().toList()..sort();
    if (l.isEmpty) return const [];
    final j = await _get('projects', {'ids': jsonEncode(l)});
    return _decode(() => [for (final p in _list(j)) MrProject.fromJson(p)]);
  }

  /// The versions of a project, filtered by Modrinth by game versions and
  /// loader (Modrinth names: see [compatibleLoaders]).
  Future<List<MrVersion>> versions(
    String project, {
    Iterable<String>? gameVersions,
    Iterable<String>? loaders,
    bool? featured,
  }) async {
    final j = await _get('project/${Uri.encodeComponent(project)}/version', {
      if (gameVersions != null) 'game_versions': jsonEncode(gameVersions.toList()),
      if (loaders != null) 'loaders': jsonEncode(loaders.toList()),
      if (featured != null) 'featured': '$featured',
    });
    return _decode(() => [for (final v in _list(j)) MrVersion.fromJson(v)]);
  }

  /// A version by id.
  Future<MrVersion> version(String id) async {
    final j = await _get('version/${Uri.encodeComponent(id)}');
    return _decode(() => MrVersion.fromJson(j));
  }

  /// Several versions by id.
  Future<List<MrVersion>> versionsByIds(Iterable<String> ids) async {
    final l = ids.toSet().toList()..sort();
    if (l.isEmpty) return const [];
    final j = await _get('versions', {'ids': jsonEncode(l)});
    return _decode(() => [for (final v in _list(j)) MrVersion.fromJson(v)]);
  }

  /// Recognizes files from their hashes: hash → version (unknown ones are
  /// missing from the map).
  Future<Map<String, MrVersion>> versionFiles(
    Iterable<String> hashes, {
    MrHash algorithm = MrHash.sha1,
  }) async {
    final l = hashes.map((h) => h.toLowerCase()).toSet().toList()..sort();
    if (l.isEmpty) return const {};
    final j = await _post('version_files', {
      'hashes': l,
      'algorithm': algorithm.name,
    }, ttl: hashCacheTtl);
    return _decode(() => _versionMap(j));
  }

  /// Latest compatible version for each file: hash → version (the same one
  /// too, if it is already the latest).
  Future<Map<String, MrVersion>> updates(
    Iterable<String> hashes, {
    MrHash algorithm = MrHash.sha1,
    required Iterable<String> loaders,
    required Iterable<String> gameVersions,
  }) async {
    final l = hashes.map((h) => h.toLowerCase()).toSet().toList()..sort();
    if (l.isEmpty) return const {};
    final j = await _post('version_files/update', {
      'hashes': l,
      'algorithm': algorithm.name,
      'loaders': loaders.toList(),
      'game_versions': gameVersions.toList(),
    }, ttl: cacheTtl);
    return _decode(() => _versionMap(j));
  }

  /// Game versions known to Modrinth.
  Future<List<MrGameVersion>> gameVersions() async {
    final j = await _get('tag/game_version', const {}, const Duration(hours: 6));
    return _decode(() => [for (final v in _list(j)) MrGameVersion.fromJson(v)]);
  }

  // ---------------------------------------------------------------- transport

  Future<Object?> _get(String path, [Map<String, String> q = const {}, Duration? ttl]) =>
      _call('GET', base.resolve(path).replace(queryParameters: q.isEmpty ? null : q), null, ttl);

  Future<Object?> _post(String path, Object body, {Duration? ttl}) =>
      _call('POST', base.resolve(path), utf8.encode(jsonEncode(body)), ttl);

  Future<Object?> _call(String method, Uri url, List<int>? body, Duration? ttl) async {
    final key = '$method $url${body == null ? '' : ' ${utf8.decode(body)}'}';
    final hit = await _cache.get(key);
    if (hit != null && hit.expiresAtMs > _now()) return _json(hit.body);
    final bytes = await _send(method, url, body);
    await _cache.put(key, CachedBody(bytes, _now() + (ttl ?? cacheTtl).inMilliseconds));
    return _json(bytes);
  }

  Future<Uint8List> _send(String method, Uri url, List<int>? body) async {
    for (var attempt = 0; ; attempt++) {
      await _waitForLimit();
      final HttpRes res;
      try {
        res = await _t.send(
          HttpReq(
            method,
            url,
            headers: {
              'User-Agent': userAgent,
              'Accept': 'application/json',
              if (body != null) 'Content-Type': 'application/json',
            },
            body: body,
          ),
        );
      } on HttpUnavailable catch (e) {
        if (attempt >= maxRetries) throw ModrinthUnavailable(e);
        await _sleep(_backoff(attempt));
        continue;
      }
      _readLimit(res.headers);
      if (res.ok) {
        try {
          return await res.readAll(max: 32 << 20);
        } on HttpBodyTooLarge {
          throw const ModrinthException(0, 'response too large');
        }
      }
      if (res.status == 429 && attempt < maxRetries) {
        await res.drain();
        await _sleep(_retryAfter(res.headers) ?? _backoff(attempt));
        continue;
      }
      if (res.status >= 500 && attempt < maxRetries) {
        await res.drain();
        await _sleep(_backoff(attempt));
        continue;
      }
      final b = await res.readAll(max: 1 << 20).catchError((Object _) => Uint8List(0));
      if (res.status >= 500 || res.status == 429) {
        throw ModrinthUnavailable(ModrinthException(res.status, _describe(b)));
      }
      throw ModrinthException(res.status, _describe(b), error: _errorCode(b));
    }
  }

  Duration _backoff(int attempt) {
    final ms = 1000 * (1 << attempt.clamp(0, 6));
    return Duration(milliseconds: ms.clamp(0, maxWait.inMilliseconds));
  }

  /// `Retry-After` (seconds) or `X-Ratelimit-Reset` (seconds to the reset).
  Duration? _retryAfter(Map<String, String> h) {
    final s = int.tryParse(h['retry-after'] ?? '') ?? int.tryParse(h['x-ratelimit-reset'] ?? '');
    if (s == null || s < 0) return null;
    final d = Duration(seconds: s);
    return d > maxWait ? maxWait : d;
  }

  void _readLimit(Map<String, String> h) {
    final limit = int.tryParse(h['x-ratelimit-limit'] ?? '');
    final rem = int.tryParse(h['x-ratelimit-remaining'] ?? '');
    final reset = int.tryParse(h['x-ratelimit-reset'] ?? '');
    if (limit == null || rem == null || reset == null) return;
    _rate = RateLimit(limit: limit, remaining: rem, resetMs: _now() + reset * 1000);
  }

  /// With the limit exhausted it waits for the reset (at most [maxWait]).
  Future<void> _waitForLimit() async {
    final r = _rate;
    if (r == null || r.remaining > 0) return;
    final wait = r.resetMs - _now();
    if (wait > 0) {
      await _sleep(Duration(milliseconds: wait.clamp(0, maxWait.inMilliseconds)));
    }
    _rate = null;
  }

  static Object? _json(Uint8List b) {
    try {
      return jsonDecode(utf8.decode(b));
    } on FormatException catch (e) {
      throw ModrinthException(0, 'invalid JSON: ${e.message}');
    }
  }

  static T _decode<T>(T Function() f) {
    try {
      return f();
    } on FormatException catch (e) {
      throw ModrinthException(0, 'unexpected response: ${e.message}');
    }
  }

  static List<Object?> _list(Object? j) =>
      j is List<Object?> ? j : throw const FormatException('expected a list');

  static Map<String, MrVersion> _versionMap(Object? j) {
    if (j is! Map<String, Object?>) throw const FormatException('expected an object');
    return {for (final e in j.entries) e.key.toLowerCase(): MrVersion.fromJson(e.value)};
  }

  static String _describe(Uint8List b) {
    try {
      final j = jsonDecode(utf8.decode(b));
      if (j is Map<String, Object?> && j['description'] is String) {
        return j['description']! as String;
      }
    } on FormatException {
      // body is not JSON
    }
    return 'HTTP error';
  }

  static String? _errorCode(Uint8List b) {
    try {
      final j = jsonDecode(utf8.decode(b));
      if (j is Map<String, Object?> && j['error'] is String) return j['error']! as String;
    } on FormatException {
      // body is not JSON
    }
    return null;
  }
}

/// Search facets: AND lists of OR lists, as Modrinth wants. For modpacks the
/// loader is the exact one (a Fabric modpack is not a Quilt modpack); for
/// mods Quilt includes Fabric.
List<List<String>> searchFacets({
  String projectType = 'mod',
  String? gameVersion,
  Loader? loader,
  Iterable<String> categories = const [],
  PackSide? side,
}) => [
  ['project_type:$projectType'],
  if (gameVersion != null) ['versions:$gameVersion'],
  if (loader != null && loader != Loader.vanilla)
    [
      for (final l in projectType == 'modpack' ? [mrLoader(loader)] : compatibleLoaders(loader))
        'categories:$l',
    ],
  for (final c in categories) ['categories:$c'],
  if (side != null && side.onClient) ['client_side:required', 'client_side:optional'],
  if (side != null && side.onServer) ['server_side:required', 'server_side:optional'],
];
