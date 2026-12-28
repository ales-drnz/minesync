// Models of the Modrinth API v2 responses (https://docs.modrinth.com): only
// the fields MineSync needs. Tolerant decoding of the descriptive fields (a
// new enum value becomes `unknown`), strict on those needed to download and
// verify (id, URL, hash, size).
import 'json.dart';
import 'pack.dart';

/// `client_side` / `server_side` of a project.
enum MrEnv {
  required,
  optional,
  unsupported,
  unknown;

  static MrEnv parse(Object? v) => values.firstWhere((e) => e.name == v, orElse: () => unknown);

  bool get supported => this == required || this == optional;
}

/// Side and «optional for players» from the two Modrinth fields:
/// - client only → client (optional if `client_side` is optional);
/// - server only → server;
/// - both → both (optional for players if `client_side` is optional: the
///   server loads it anyway);
/// - no information → both (the admin can change it).
(PackSide, bool) sideFromEnv(MrEnv client, MrEnv server) {
  final c = client.supported, s = server.supported;
  if (c && !s && server == MrEnv.unsupported) return (PackSide.client, client == MrEnv.optional);
  if (s && !c && client == MrEnv.unsupported) return (PackSide.server, false);
  if (c && s) return (PackSide.both, client == MrEnv.optional);
  if (c) return (PackSide.both, client == MrEnv.optional);
  if (s) return (PackSide.both, false);
  return (PackSide.both, false);
}

/// Version type.
enum MrVersionType {
  release,
  beta,
  alpha;

  static MrVersionType parse(Object? v) =>
      values.firstWhere((e) => e.name == v, orElse: () => alpha);
}

/// Dependency type.
enum MrDependencyType {
  required,
  optional,
  incompatible,
  embedded;

  static MrDependencyType parse(Object? v) =>
      values.firstWhere((e) => e.name == v, orElse: () => optional);
}

/// A project (`GET /project/{id}`).
final class MrProject {
  const MrProject({
    required this.id,
    required this.slug,
    required this.title,
    this.projectType = 'mod',
    this.clientSide = MrEnv.unknown,
    this.serverSide = MrEnv.unknown,
    this.iconUrl,
    this.sourceUrl,
    this.body = '',
    this.issuesUrl,
    this.wikiUrl,
    this.discordUrl,
  });

  factory MrProject.fromJson(Object? j) {
    final m = jsonObject(j, 'project');
    return MrProject(
      id: _id(m, 'id'),
      slug: _optStr(m, 'slug') ?? _id(m, 'id'),
      title: _optStr(m, 'title') ?? '',
      projectType: _optStr(m, 'project_type') ?? 'mod',
      clientSide: MrEnv.parse(m['client_side']),
      serverSide: MrEnv.parse(m['server_side']),
      iconUrl: _url(m['icon_url']),
      sourceUrl: _url(m['source_url']),
      body: _optStr(m, 'body') ?? '',
      issuesUrl: _url(m['issues_url']),
      wikiUrl: _url(m['wiki_url']),
      discordUrl: _url(m['discord_url']),
    );
  }

  final String id;
  final String slug;
  final String title;
  final String projectType;
  final MrEnv clientSide;
  final MrEnv serverSide;
  final String? iconUrl;

  final String? sourceUrl;

  /// Long description in Markdown (may contain HTML: whoever shows it
  /// treats it as text, see [plainMarkdown]).
  final String body;
  final String? issuesUrl;
  final String? wikiUrl;
  final String? discordUrl;

  /// Project page on Modrinth.
  String get pageUrl => 'https://modrinth.com/$projectType/$slug';

  (PackSide, bool) get side => sideFromEnv(clientSide, serverSide);
}

/// A search result (`GET /search`).
final class MrSearchHit {
  const MrSearchHit({
    required this.projectId,
    required this.slug,
    required this.title,
    this.description = '',
    this.author = '',
    this.projectType = 'mod',
    this.categories = const [],
    this.gameVersions = const [],
    this.downloads = 0,
    this.iconUrl,
    this.serverSide = MrEnv.unknown,
  });

  factory MrSearchHit.fromJson(Object? j) {
    final m = jsonObject(j, 'hit');
    return MrSearchHit(
      projectId: _id(m, 'project_id'),
      slug: _optStr(m, 'slug') ?? _id(m, 'project_id'),
      title: _optStr(m, 'title') ?? '',
      description: _optStr(m, 'description') ?? '',
      author: _optStr(m, 'author') ?? '',
      projectType: _optStr(m, 'project_type') ?? 'mod',
      categories: _strings(m, 'categories'),
      gameVersions: _strings(m, 'versions'),
      downloads: _optInt(m, 'downloads') ?? 0,
      iconUrl: _url(m['icon_url']),
      serverSide: MrEnv.parse(m['server_side']),
    );
  }

  final String projectId;
  final String slug;
  final String title;
  final String description;
  final String author;
  final String projectType;

  /// Categories, including loaders (`fabric`, `neoforge`…).
  final List<String> categories;
  final List<String> gameVersions;
  final int downloads;
  final String? iconUrl;
  final MrEnv serverSide;

  String get pageUrl => 'https://modrinth.com/$projectType/$slug';
}

/// A page of results.
final class MrSearchResult {
  const MrSearchResult({required this.hits, this.total = 0});

  factory MrSearchResult.fromJson(Object? j) {
    final m = jsonObject(j, 'search');
    final hits = m['hits'];
    if (hits is! List<Object?>) throw const FormatException('hits: expected a list');
    return MrSearchResult(
      hits: [for (final h in hits) MrSearchHit.fromJson(h)],
      total: _optInt(m, 'total_hits') ?? hits.length,
    );
  }

  final List<MrSearchHit> hits;
  final int total;
}

/// A file of a version.
final class MrFile {
  const MrFile({
    required this.url,
    required this.filename,
    required this.size,
    required this.sha1,
    required this.sha512,
    this.primary = false,
  });

  factory MrFile.fromJson(Object? j) {
    final m = jsonObject(j, 'file');
    final h = jsonObject(m['hashes'], 'hashes');
    final url = jsonString(m, 'url');
    if (!isHttpsUrl(url)) throw FormatException('invalid url: $url');
    final sha1 = jsonString(h, 'sha1').toLowerCase(),
        sha512 = jsonString(h, 'sha512').toLowerCase();
    if (!isSha1(sha1) || !isSha512(sha512)) throw const FormatException('invalid hashes');
    final name = jsonString(m, 'filename');
    if (name.isEmpty || name.contains('/') || name.contains(r'\')) {
      throw FormatException('invalid file name: $name');
    }
    return MrFile(
      url: url,
      filename: name,
      size: _optInt(m, 'size') ?? 0,
      sha1: sha1,
      sha512: sha512,
      primary: m['primary'] == true,
    );
  }

  final String url;
  final String filename;
  final int size;
  final String sha1;
  final String sha512;
  final bool primary;
}

/// A dependency of a version.
final class MrDependency {
  const MrDependency({required this.type, this.projectId, this.versionId});

  factory MrDependency.fromJson(Object? j) {
    final m = jsonObject(j, 'dependency');
    return MrDependency(
      type: MrDependencyType.parse(m['dependency_type']),
      projectId: _optStr(m, 'project_id'),
      versionId: _optStr(m, 'version_id'),
    );
  }

  final MrDependencyType type;
  final String? projectId;

  /// Exact version required, if the author specified it.
  final String? versionId;
}

/// A version of a project.
final class MrVersion {
  const MrVersion({
    required this.id,
    required this.projectId,
    required this.versionNumber,
    required this.files,
    this.name = '',
    this.versionType = MrVersionType.release,
    this.gameVersions = const [],
    this.loaders = const [],
    this.featured = false,
    this.datePublished = 0,
    this.dependencies = const [],
  });

  factory MrVersion.fromJson(Object? j) {
    final m = jsonObject(j, 'version');
    final files = m['files'];
    if (files is! List<Object?>) throw const FormatException('files: expected a list');
    final deps = m['dependencies'];
    final date = _optStr(m, 'date_published');
    return MrVersion(
      id: _id(m, 'id'),
      projectId: _id(m, 'project_id'),
      versionNumber: _optStr(m, 'version_number') ?? '',
      name: _optStr(m, 'name') ?? '',
      versionType: MrVersionType.parse(m['version_type']),
      gameVersions: _strings(m, 'game_versions'),
      loaders: _strings(m, 'loaders'),
      featured: m['featured'] == true,
      datePublished: date == null
          ? 0
          : (DateTime.tryParse(date)?.millisecondsSinceEpoch ??
                (throw FormatException('invalid date_published: $date'))),
      files: [for (final f in files) MrFile.fromJson(f)],
      dependencies: deps is List<Object?> ? [for (final d in deps) MrDependency.fromJson(d)] : [],
    );
  }

  final String id;
  final String projectId;
  final String versionNumber;
  final String name;
  final MrVersionType versionType;
  final List<String> gameVersions;
  final List<String> loaders;
  final bool featured;

  /// ms since the epoch.
  final int datePublished;
  final List<MrFile> files;
  final List<MrDependency> dependencies;

  /// The main file (the `primary` one, otherwise the first).
  MrFile? get primaryFile => files.where((f) => f.primary).firstOrNull ?? files.firstOrNull;

  Iterable<MrDependency> ofType(MrDependencyType t) => dependencies.where((d) => d.type == t);
}

/// A version of the game (`GET /tag/game_version`).
final class MrGameVersion {
  const MrGameVersion({required this.version, required this.versionType});

  factory MrGameVersion.fromJson(Object? j) {
    final m = jsonObject(j, 'game_version');
    return MrGameVersion(
      version: jsonString(m, 'version'),
      versionType: _optStr(m, 'version_type') ?? 'release',
    );
  }

  final String version;

  /// `release`, `snapshot`, `alpha` or `beta`.
  final String versionType;
}

// ---------------------------------------------------------------- helper

final _idRe = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

String _id(Map<String, Object?> m, String k) {
  final v = jsonString(m, k);
  return _idRe.hasMatch(v) ? v : throw FormatException('$k: invalid id');
}

String? _optStr(Map<String, Object?> m, String k) {
  final v = m[k];
  return v is String ? v : null;
}

int? _optInt(Map<String, Object?> m, String k) {
  final v = m[k];
  return v is int ? v : null;
}

List<String> _strings(Map<String, Object?> m, String k) {
  final v = m[k];
  if (v is! List<Object?>) return const [];
  return [for (final s in v) ?(s is String ? s : null)];
}

String? _url(Object? v) => v is String && isHttpsUrl(v, allowHttp: true) ? v : null;
