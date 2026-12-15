// API v1 models. Strict decoding: a missing or wrongly typed required field
// is a FormatException, never an invented value.
import 'admin.dart';
import 'event_types.dart';
import 'json.dart';
import 'manifest.dart';

/// API version served under /api/v1.
const int apiVersion = 1;

/// Mandatory header on requests that change state.
const String csrfHeader = 'X-MineSync';

/// Request id: chosen by the client (so it is known even if the response
/// never arrives), the hub sends it back and writes it in its logs.
const String requestIdHeader = 'X-Request-Id';

/// Acceptable id: 8–32 lowercase hexadecimal digits.
bool validRequestId(String? s) => s != null && RegExp(r'^[0-9a-f]{8,32}$').hasMatch(s);

/// Profile of a space.
enum Profile {
  minecraft,
  generic;

  static Profile parse(Object? v) => switch (v) {
    'minecraft' => minecraft,
    'generic' => generic,
    _ => throw FormatException('unknown profile: $v'),
  };
}

/// Who is calling.
final class Me {
  const Me({required this.id, required this.name, required this.admin});

  factory Me.fromJson(Object? j) {
    final m = obj(j, 'me');
    return Me(id: str(m, 'id'), name: str(m, 'name'), admin: m['admin'] == true);
  }

  /// ZeroTier node id.
  final String id;
  final String name;
  final bool admin;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'admin': admin};
}

/// Disk space of the hub, in bytes.
final class DiskInfo {
  const DiskInfo({required this.free, required this.total, required this.minFree});

  factory DiskInfo.fromJson(Object? j) {
    final m = obj(j, 'disk');
    return DiskInfo(
      free: integer(m, 'free'),
      total: integer(m, 'total'),
      minFree: integer(m, 'minFree'),
    );
  }

  final int free;
  final int total;

  /// Below this threshold the hub rejects saves.
  final int minFree;

  Map<String, Object?> toJson() => {'free': free, 'total': total, 'minFree': minFree};
}

/// `GET /hub`.
final class HubInfo {
  const HubInfo({
    required this.name,
    required this.version,
    required this.api,
    required this.time,
    required this.disk,
    required this.me,
    this.language = 'auto',
    this.dnsZone,
  });

  factory HubInfo.fromJson(Object? j) {
    final m = obj(j, 'hub');
    return HubInfo(
      name: str(m, 'name'),
      version: str(m, 'version'),
      api: integer(m, 'api'),
      time: integer(m, 'time'),
      disk: DiskInfo.fromJson(m['disk']),
      me: Me.fromJson(m['me']),
      language: optStr(m, 'language') ?? 'auto',
      dnsZone: optStr(m, 'dnsZone'),
    );
  }

  final String name;
  final String version;
  final int api;

  /// Default language of the messages («Admin › General»): `auto`, `it`, `en`.
  final String language;

  /// DNS zone of the servers, if the built-in DNS is on.
  final String? dnsZone;

  /// Hub time in milliseconds since the epoch.
  final int time;
  final DiskInfo disk;
  final Me me;

  Map<String, Object?> toJson() => {
    'name': name,
    'version': version,
    'api': api,
    'time': time,
    'disk': disk.toJson(),
    'me': me.toJson(),
    'language': language,
    if (dnsZone != null) 'dnsZone': dnsZone,
  };
}

/// Information that the host publishes with the lock.
final class LockInfo {
  const LockInfo({
    this.client = '',
    this.action,
    this.players = const [],
    this.port,
    this.address,
    this.lan,
    this.ready,
    this.saves,
  });

  factory LockInfo.fromJson(Object? j) {
    if (j == null) return const LockInfo();
    final m = obj(j, 'info');
    // a field of the wrong type is a FormatException (400 on the hub), never
    // a TypeError (500)
    return LockInfo(
      client: optStr(m, 'client') ?? '',
      action: optStr(m, 'action'),
      players: strings(m, 'players'),
      port: optInt(m, 'port'),
      address: optStr(m, 'address'),
      lan: optStr(m, 'lan'),
      ready: optBool(m, 'ready'),
      saves: optInt(m, 'saves'),
    );
  }

  /// Version of the hosting client.
  final String client;

  /// What the lock holder is doing: `play` (game session) or `push`.
  final String? action;
  final List<String> players;
  final int? port;
  final String? address;

  /// LAN address of the host, only for split-horizon DNS: the hub keeps it
  /// to itself and never returns it in responses.
  final String? lan;

  /// The server accepts players (`play`): false while it starts or restarts
  /// after a crash, null if the client does not say (old versions). The hub
  /// probes the port only once this is true.
  final bool? ready;

  /// Successful automatic saves in the session (`play`), including those
  /// with nothing to upload because the world did not change (empty server
  /// paused): no new generation, but the hub already has everything. The bot
  /// uses it to avoid pointless alerts; null from old clients.
  final int? saves;

  /// Copy without the LAN address, as the hub serves it.
  LockInfo public() => lan == null
      ? this
      : LockInfo(
          client: client,
          action: action,
          players: players,
          port: port,
          address: address,
          ready: ready,
          saves: saves,
        );

  Map<String, Object?> toJson() => {
    'client': client,
    'action': ?action,
    'players': players,
    if (port != null) 'port': port,
    if (address != null) 'address': address,
    if (lan != null) 'lan': lan,
    'ready': ?ready,
    'saves': ?saves,
  };
}

/// State of a space's lock, if someone holds it.
final class LockHolder {
  const LockHolder({
    required this.memberId,
    required this.name,
    required this.since,
    required this.lastBeat,
    required this.stale,
    required this.info,
    this.ip,
    this.portCheck,
  });

  factory LockHolder.fromJson(Object? j) {
    final m = obj(j, 'lock');
    return LockHolder(
      memberId: str(m, 'memberId'),
      name: str(m, 'name'),
      since: integer(m, 'since'),
      lastBeat: integer(m, 'lastBeat'),
      stale: m['stale'] == true,
      info: LockInfo.fromJson(m['info']),
      ip: optStr(m, 'ip'),
      portCheck: m['portCheck'] == null ? null : PortCheck.fromJson(m['portCheck']),
    );
  }

  final String memberId;
  final String name;
  final int since;
  final int lastBeat;

  /// Heartbeat lost beyond the TTL: anyone can take the lock.
  final bool stale;
  final LockInfo info;

  /// Address from which the hub sees the host (the socket, never a client
  /// value): it is the «Direct IP» and the DNS answer.
  final String? ip;

  /// Last probe of the game port made by the hub.
  final PortCheck? portCheck;

  Map<String, Object?> toJson() => {
    'memberId': memberId,
    'name': name,
    'since': since,
    'lastBeat': lastBeat,
    'stale': stale,
    'info': info.toJson(),
    if (ip != null) 'ip': ip,
    if (portCheck != null) 'portCheck': portCheck!.toJson(),
  };

  /// Precondition of a forced takeover (`expect`): identifies this lock, that
  /// is who holds it and since when, without the token.
  Map<String, Object?> expectJson() => {'memberId': memberId, 'since': since};
}

/// Outcome of the probe of the host's port.
enum PortState {
  /// Probe in progress or not yet done.
  pending,
  reachable,
  blocked,

  /// Probe off («Admin › Game sessions») or push-only lock.
  off;

  static PortState parse(Object? v) => enumOf(values, v, 'port state');
}

/// Port probe: the hub opens a TCP connection to [LockHolder.ip] on the
/// published port, never to a host chosen by the client.
final class PortCheck {
  const PortCheck({required this.state, this.port, this.checkedAt});

  factory PortCheck.fromJson(Object? j) {
    final m = obj(j, 'portCheck');
    return PortCheck(
      state: PortState.parse(m['state']),
      port: optInt(m, 'port'),
      checkedAt: optInt(m, 'checkedAt'),
    );
  }

  final PortState state;
  final int? port;

  /// End of the last probe (ms since the epoch); null while `pending`.
  final int? checkedAt;

  Map<String, Object?> toJson() => {
    'state': state.name,
    if (port != null) 'port': port,
    if (checkedAt != null) 'checkedAt': checkedAt,
  };
}

/// Lock granted.
final class LockGrant {
  const LockGrant({required this.token, required this.ttlMs, required this.heartbeatMs});

  factory LockGrant.fromJson(Object? j) {
    final m = obj(j, 'grant');
    return LockGrant(
      token: str(m, 'token'),
      ttlMs: integer(m, 'ttlMs'),
      heartbeatMs: integer(m, 'heartbeatMs'),
    );
  }

  final String token;
  final int ttlMs;
  final int heartbeatMs;

  Map<String, Object?> toJson() => {'token': token, 'ttlMs': ttlMs, 'heartbeatMs': heartbeatMs};
}

enum GenerationKind {
  push,
  autosave,
  restore;

  static GenerationKind parse(Object? v) => values.firstWhere(
    (k) => k.name == v,
    orElse: () => throw FormatException('unknown generation kind: $v'),
  );
}

/// Counts of a generation relative to the previous one.
final class GenerationStats {
  const GenerationStats({
    required this.files,
    required this.size,
    this.added = 0,
    this.changed = 0,
    this.removed = 0,
  });

  factory GenerationStats.fromJson(Object? j) {
    final m = obj(j, 'stats');
    return GenerationStats(
      files: integer(m, 'files'),
      size: integer(m, 'size'),
      added: m['added'] as int? ?? 0,
      changed: m['changed'] as int? ?? 0,
      removed: m['removed'] as int? ?? 0,
    );
  }

  final int files;
  final int size;
  final int added;
  final int changed;
  final int removed;

  Map<String, Object?> toJson() => {
    'files': files,
    'size': size,
    'added': added,
    'changed': changed,
    'removed': removed,
  };
}

/// Summary of a generation (without manifest).
final class GenerationSummary {
  const GenerationSummary({
    required this.n,
    required this.parent,
    required this.digest,
    required this.authorId,
    required this.author,
    required this.message,
    required this.ts,
    required this.kind,
    required this.stats,
    this.restoredFrom,
    this.restoredPath,
    this.damaged = const [],
  });

  factory GenerationSummary.fromJson(Object? j) {
    final m = obj(j, 'generation');
    return GenerationSummary(
      n: integer(m, 'n'),
      parent: integer(m, 'parent'),
      digest: str(m, 'digest'),
      authorId: str(m, 'authorId'),
      author: str(m, 'author'),
      message: m['message'] as String? ?? '',
      ts: integer(m, 'ts'),
      kind: GenerationKind.parse(m['kind']),
      stats: GenerationStats.fromJson(m['stats']),
      restoredFrom: m['restoredFrom'] as int?,
      restoredPath: optStr(m, 'restoredPath'),
      damaged: optListOf(m, 'damaged', DamagedFile.fromJson),
    );
  }

  /// Number, from 1. The empty space is generation 0.
  final int n;
  final int parent;
  final String digest;
  final String authorId;
  final String author;
  final String message;
  final int ts;
  final GenerationKind kind;
  final GenerationStats stats;
  final int? restoredFrom;

  /// With restore-file: the only file taken back from [restoredFrom].
  final String? restoredPath;

  /// Files reported damaged by the client at push time (B-GEN-11).
  final List<DamagedFile> damaged;

  Map<String, Object?> toJson() => {
    'n': n,
    'parent': parent,
    'digest': digest,
    'authorId': authorId,
    'author': author,
    'message': message,
    'ts': ts,
    'kind': kind.name,
    'stats': stats.toJson(),
    if (restoredFrom != null) 'restoredFrom': restoredFrom,
    if (restoredPath != null) 'restoredPath': restoredPath,
    if (damaged.isNotEmpty) 'damaged': [for (final d in damaged) d.toJson()],
  };
}

/// A world file that the client found damaged (e.g. a region file with
/// unreadable chunks). It travels with the push and stays in the
/// generation.
final class DamagedFile {
  const DamagedFile({required this.path, this.bad, this.total});

  factory DamagedFile.fromJson(Object? j) {
    final m = obj(j, 'damaged');
    return DamagedFile(path: str(m, 'path'), bad: optInt(m, 'bad'), total: optInt(m, 'total'));
  }

  final String path;

  /// Unreadable chunks and chunks present, if the format counts them.
  final int? bad;
  final int? total;

  Map<String, Object?> toJson() => {
    'path': path,
    if (bad != null) 'bad': bad,
    if (total != null) 'total': total,
  };
}

/// A complete generation.
final class Generation {
  const Generation(this.summary, this.manifest);

  factory Generation.fromJson(Object? j) {
    final m = obj(j, 'generation');
    return Generation(GenerationSummary.fromJson(m), Manifest.fromJson(m['manifest']));
  }

  final GenerationSummary summary;
  final Manifest manifest;

  int get n => summary.n;
  String get digest => summary.digest;

  Map<String, Object?> toJson() => {...summary.toJson(), 'manifest': manifest.toJson()};
}

/// The head of an empty space: generation 0, empty manifest.
final String emptyDigest = Manifest.empty.digest();

/// Summary of a space.
final class SpaceSummary {
  const SpaceSummary({
    required this.id,
    required this.name,
    required this.profile,
    required this.createdAt,
    required this.head,
    required this.lock,
    this.dnsName,
    this.world,
    this.worldPending = false,
    this.lastSession,
  });

  factory SpaceSummary.fromJson(Object? j) {
    final m = obj(j, 'space');
    return SpaceSummary(
      id: str(m, 'id'),
      name: str(m, 'name'),
      profile: Profile.parse(m['profile']),
      createdAt: integer(m, 'createdAt'),
      head: m['head'] == null ? null : GenerationSummary.fromJson(m['head']),
      lock: m['lock'] == null ? null : LockHolder.fromJson(m['lock']),
      dnsName: optStr(m, 'dnsName'),
      world: m['world'] == null ? null : WorldChip.fromJson(m['world']),
      worldPending: m['worldPending'] == true,
      lastSession: m['lastSession'] == null ? null : SessionRecord.fromJson(m['lastSession']),
    );
  }

  final String id;
  final String name;
  final Profile profile;
  final int createdAt;

  /// null until anyone has ever saved.
  final GenerationSummary? head;
  final LockHolder? lock;

  /// `zerotier.<id>.<zone>`, only with the built-in DNS on (B-DNS-01).
  final String? dnsName;

  /// Minecraft version, loader and mod count of the HEAD.
  final WorldChip? world;

  /// [world] is still that of a previous version: the hub is recomputing it
  /// for the HEAD and clients will re-read it shortly.
  final bool worldPending;

  /// The last finished game session.
  final SessionRecord? lastSession;

  int get headN => head?.n ?? 0;
  String get headDigest => head?.digest ?? emptyDigest;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'profile': profile.name,
    'createdAt': createdAt,
    'head': head?.toJson(),
    'lock': lock?.toJson(),
    if (dnsName != null) 'dnsName': dnsName,
    if (world != null) 'world': world!.toJson(),
    if (worldPending) 'worldPending': true,
    if (lastSession != null) 'lastSession': lastSession!.toJson(),
  };
}

/// Loader of the server.
enum Loader {
  vanilla,
  fabric,
  quilt,
  forge,
  neoforge,
  paper;

  static Loader parse(Object? v) => enumOf(values, v, 'loader');
}

/// Summary of the world in the HEAD for the cards: «Minecraft 1.21.1 ·
/// Fabric · 42 mods». Computed by the hub and cached per generation.
final class WorldChip {
  const WorldChip({this.mcVersion, this.loader, this.loaderVersion, this.mods = 0});

  factory WorldChip.fromJson(Object? j) {
    final m = obj(j, 'world');
    return WorldChip(
      mcVersion: optStr(m, 'mcVersion'),
      loader: m['loader'] == null ? null : Loader.parse(m['loader']),
      loaderVersion: optStr(m, 'loaderVersion'),
      mods: optInt(m, 'mods') ?? 0,
    );
  }

  final String? mcVersion;

  /// null if the hub does not recognize it.
  final Loader? loader;
  final String? loaderVersion;
  final int mods;

  Map<String, Object?> toJson() => {
    if (mcVersion != null) 'mcVersion': mcVersion,
    if (loader != null) 'loader': loader!.name,
    if (loaderVersion != null) 'loaderVersion': loaderVersion,
    'mods': mods,
  };
}

/// How a session ended.
enum SessionEnd {
  /// Still in progress.
  ongoing,
  released,

  /// Lock that became stale and was never renewed.
  stale,
  forced;

  static SessionEnd parse(Object? v) => enumOf(values, v, 'session end');
}

/// A game session, recorded by the hub from the `play` lock (take →
/// release). Manual pushes are not sessions.
final class SessionRecord {
  const SessionRecord({
    required this.memberId,
    required this.name,
    required this.start,
    this.end,
    this.ended = SessionEnd.ongoing,
    this.players = const {},
  });

  factory SessionRecord.fromJson(Object? j) {
    final m = obj(j, 'session');
    return SessionRecord(
      memberId: str(m, 'memberId'),
      name: str(m, 'name'),
      start: integer(m, 'start'),
      end: optInt(m, 'end'),
      ended: SessionEnd.parse(m['ended']),
      players: intMap(m, 'players'),
    );
  }

  /// Who hosted.
  final String memberId;
  final String name;
  final int start;

  /// null while in progress; for a stale session it is the last heartbeat.
  final int? end;
  final SessionEnd ended;

  /// Minecraft player → milliseconds in game during this session (sampled
  /// from heartbeats).
  final Map<String, int> players;

  Map<String, Object?> toJson() => {
    'memberId': memberId,
    'name': name,
    'start': start,
    if (end != null) 'end': end,
    'ended': ended.name,
    if (players.isNotEmpty) 'players': players,
  };
}

/// Detail of a space.
final class SpaceDetails {
  const SpaceDetails(
    this.summary, {
    required this.exclusions,
    required this.ownExclusions,
    this.profileExclusions = const [],
    this.settings,
    this.inherited,
    this.overrides = const {},
    this.usage,
  });

  factory SpaceDetails.fromJson(Object? j) {
    final m = obj(j, 'space');
    return SpaceDetails(
      SpaceSummary.fromJson(m),
      exclusions: strings(m, 'exclusions'),
      ownExclusions: strings(m, 'ownExclusions'),
      profileExclusions: strings(m, 'profileExclusions'),
      settings: m['settings'] == null ? null : SpaceSettings.fromJson(m['settings']),
      inherited: m['inherited'] == null ? null : SpaceSettings.fromJson(m['inherited']),
      overrides: optObj(m, 'overrides') ?? const {},
      usage: m['usage'] == null ? null : SpaceUsage.fromJson(m['usage']),
    );
  }

  final SpaceSummary summary;

  /// Effective exclusions: the profile's defaults plus its own.
  final List<String> exclusions;

  /// Exclusions added to this space.
  final List<String> ownExclusions;

  /// Exclusions inherited from the profile («Admin › Exclusions»), without the
  /// system ones ([systemExclusions]).
  final List<String> profileExclusions;

  /// Effective values of the overridable sections.
  final SpaceSettings? settings;

  /// Global values of the same sections: the ones the space inherits.
  final SpaceSettings? inherited;

  /// Own overrides, partial fields: `{sessions: {...}, history:
  /// {...}, protection: {...}}`.
  final Map<String, Object?> overrides;

  /// Disk space used (computed in the background; null if not ready).
  final SpaceUsage? usage;

  Map<String, Object?> toJson() => {
    ...summary.toJson(),
    'exclusions': exclusions,
    'ownExclusions': ownExclusions,
    if (profileExclusions.isNotEmpty) 'profileExclusions': profileExclusions,
    if (settings != null) 'settings': settings!.toJson(),
    if (inherited != null) 'inherited': inherited!.toJson(),
    if (overrides.isNotEmpty) 'overrides': overrides,
    if (usage != null) 'usage': usage!.toJson(),
  };
}

/// `POST /spaces/{id}/pushes`.
final class PushBegin {
  const PushBegin({
    required this.parent,
    required this.parentDigest,
    required this.lockToken,
    required this.manifest,
    this.message = '',
    this.kind = GenerationKind.push,
    this.confirmMassDelete = false,
    this.damaged = const [],
  });

  factory PushBegin.fromJson(Object? j) {
    final m = obj(j, 'push');
    return PushBegin(
      parent: integer(m, 'parent'),
      parentDigest: str(m, 'parentDigest'),
      lockToken: str(m, 'lockToken'),
      manifest: Manifest.fromJson(m['manifest']),
      message: optStr(m, 'message') ?? '',
      kind: m['kind'] == null ? GenerationKind.push : GenerationKind.parse(m['kind']),
      confirmMassDelete: m['confirmMassDelete'] == true,
      damaged: optListOf(m, 'damaged', DamagedFile.fromJson),
    );
  }

  final int parent;
  final String parentDigest;
  final String lockToken;
  final Manifest manifest;
  final String message;
  final GenerationKind kind;
  final bool confirmMassDelete;

  /// Manifest files found damaged by the client (B-GEN-11).
  final List<DamagedFile> damaged;

  Map<String, Object?> toJson() => {
    'parent': parent,
    'parentDigest': parentDigest,
    'lockToken': lockToken,
    'message': message,
    'kind': kind.name,
    if (confirmMassDelete) 'confirmMassDelete': true,
    if (damaged.isNotEmpty) 'damaged': [for (final d in damaged) d.toJson()],
    'manifest': manifest.toJson(),
  };
}

/// Response to [PushBegin].
final class PushStarted {
  const PushStarted({
    required this.pushId,
    required this.missing,
    this.encodings = legacyEncodings,
  });

  factory PushStarted.fromJson(Object? j) {
    final m = obj(j, 'push');
    return PushStarted(
      pushId: str(m, 'pushId'),
      missing: strings(m, 'missing'),
      encodings: m['encodings'] == null ? legacyEncodings : strings(m, 'encodings'),
    );
  }

  /// What hubs before 0.1.8, which do not say, accept.
  static const legacyEncodings = ['gzip'];

  final String pushId;

  /// Blobs the hub does not have and that must be uploaded.
  final List<String> missing;

  /// `Content-Encoding` values the hub accepts for blob uploads, besides
  /// none. Since 0.1.8: `zstd` and `gzip`.
  final List<String> encodings;

  Map<String, Object?> toJson() => {'pushId': pushId, 'missing': missing, 'encodings': encodings};
}

/// A hub event.
final class HubEvent {
  const HubEvent({
    required this.seq,
    required this.ts,
    required this.type,
    this.space,
    this.actor,
    this.data = const {},
  });

  factory HubEvent.fromJson(Object? j) {
    final m = obj(j, 'event');
    final d = m['data'];
    return HubEvent(
      seq: integer(m, 'seq'),
      ts: integer(m, 'ts'),
      type: str(m, 'type'),
      space: m['space'] as String?,
      actor: m['actor'] as String?,
      data: d is Map<String, Object?> ? d : const {},
    );
  }

  /// Lock taken or released only to upload from the app (applied mods,
  /// local changes): it is not a game.
  bool get isUpload =>
      (type == EventType.lock || type == EventType.unlock) && data['action'] == 'push';

  /// «Forced» release of one's own hanging session («Resume»): it is not
  /// someone else's takeover.
  bool get isResume => type == EventType.force && actor != null && data['from'] == actor;

  final int seq;
  final int ts;

  /// One of the names of [EventType].
  final String type;
  final String? space;
  final String? actor;
  final Map<String, Object?> data;

  Map<String, Object?> toJson() => {
    'seq': seq,
    'ts': ts,
    'type': type,
    if (space != null) 'space': space,
    if (actor != null) 'actor': actor,
    if (data.isNotEmpty) 'data': data,
  };
}

// Shared decoding helpers.

Map<String, Object?> obj(Object? v, String what) =>
    v is Map<String, Object?> ? v : throw FormatException('$what: expected an object');

String str(Map<String, Object?> m, String k) {
  final v = m[k];
  return v is String ? v : throw FormatException('$k: expected a string');
}

int integer(Map<String, Object?> m, String k) {
  final v = m[k];
  return v is int ? v : throw FormatException('$k: expected an integer');
}

List<String> strings(Map<String, Object?> m, String k) {
  final v = m[k];
  if (v == null) return const [];
  if (v is! List<Object?>) throw FormatException('$k: expected a list');
  return [for (final s in v) s is String ? s : throw FormatException('$k: expected strings')];
}

/// Reserved messages of the session's automatic uploads: apps show them
/// translated into the reader's language (ms_l10n `autoMessage`).
abstract final class AutoMessage {
  /// Final upload when the server closes.
  static const sessionEnd = '@session-end';

  /// Local changes left over from a previous session, uploaded before
  /// starting the server.
  static const recovered = '@recovered';

  /// State saved after a server crash.
  static const afterCrash = '@after-crash';

  static const all = [sessionEnd, recovered, afterCrash];
}
