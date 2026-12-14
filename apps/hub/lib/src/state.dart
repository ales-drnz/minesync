// In-memory state of the hub: descriptor and head of every space, locks,
// push sessions. The on-disk shapes (space.json, lock.json, pushes/*.json)
// are defined here next to the classes.
import 'dart:collection';
import 'dart:math' show max;

import 'package:ms_protocol/ms_protocol.dart';

import 'clock.dart';
import 'mutex.dart';

/// space.json.
final class SpaceMeta {
  SpaceMeta({
    required this.id,
    required this.name,
    required this.profile,
    required this.createdAt,
    List<String> exclusions = const [],
    Map<String, Object?> overrides = const {},
  }) : exclusions = List.unmodifiable(exclusions),
       overrides = Map.unmodifiable(overrides);

  factory SpaceMeta.fromJson(Object? j) {
    if (j is! Map<String, Object?>) throw const FormatException('space.json: expected an object');
    final id = j['id'], name = j['name'], created = j['createdAt'];
    if (id is! String || name is! String || created is! int) {
      throw const FormatException('space.json: missing fields');
    }
    final ex = j['exclusions'];
    final ov = j['overrides'];
    return SpaceMeta(
      id: id,
      name: name,
      profile: Profile.parse(j['profile']),
      createdAt: created,
      exclusions: ex is List<Object?> ? [for (final e in ex) e is String ? e : '$e'] : const [],
      overrides: ov is Map<String, Object?> ? ov : const {},
    );
  }

  final String id;
  final String name;
  final Profile profile;
  final int createdAt;

  /// The space's own exclusions (in addition to the profile's).
  final List<String> exclusions;

  /// Settings overridden for this space (sessions, history and protection
  /// sections, partial fields).
  final Map<String, Object?> overrides;

  SpaceMeta copyWith({String? name, List<String>? exclusions, Map<String, Object?>? overrides}) =>
      SpaceMeta(
        id: id,
        name: name ?? this.name,
        profile: profile,
        createdAt: createdAt,
        exclusions: exclusions ?? this.exclusions,
        overrides: overrides ?? this.overrides,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'profile': profile.name,
    'createdAt': createdAt,
    'exclusions': exclusions,
    'overrides': overrides,
  };
}

/// Lock of a space. Deadlines use the monotonic clock; the wall time is only
/// used to show since when.
final class LockState {
  LockState({
    required this.token,
    required this.memberId,
    required this.name,
    required this.since,
    required this.lastBeat,
    required this.lastBeatMono,
    required this.info,
    this.ip,
  });

  /// From the saved lock.json. After a restart the monotonic time starts
  /// over: a live lock resumes as if just renewed, so its holder gets a full
  /// TTL to show up again; one that was already unresponsive before shutdown
  /// stays that way, with its last heartbeat and no new `stale` event.
  factory LockState.fromJson(Object? j, Clock clock, Duration ttl) {
    if (j is! Map<String, Object?>) throw const FormatException('lock.json: expected an object');
    final token = j['token'], member = j['memberId'], name = j['name'], since = j['since'];
    if (token is! String || member is! String || name is! String || since is! int) {
      throw const FormatException('lock.json: missing fields');
    }
    final beat = j['lastBeat'];
    if (j['stale'] == true && beat is int) {
      // silence already beyond the TTL: the deadline stays in the past on
      // the new monotonic clock too
      final silent = max(ttl.inMilliseconds + 1, clock.wallMs() - beat);
      return LockState(
        token: token,
        memberId: member,
        name: name,
        since: since,
        lastBeat: beat,
        lastBeatMono: clock.monoMs() - silent,
        info: LockInfo.fromJson(j['info']),
        ip: j['ip'] is String ? j['ip'] as String : null,
      )..staleNotified = true;
    }
    return LockState(
      token: token,
      memberId: member,
      name: name,
      since: since,
      lastBeat: clock.wallMs(),
      lastBeatMono: clock.monoMs(),
      info: LockInfo.fromJson(j['info']),
      ip: j['ip'] is String ? j['ip'] as String : null,
    );
  }

  final String token;
  final String memberId;

  /// Just a label: the authority is the token.
  String name;
  final int since;
  int lastBeat;
  int lastBeatMono;
  LockInfo info;

  /// Address of the host as seen on the socket (canonical form): it is the
  /// direct IP, the DNS answer and the only target of the port test.
  String? ip;

  /// The `stale` event has already been published for this silence.
  bool staleNotified = false;

  /// Outcome of the port test (port_check.dart); in memory only.
  PortCheck? portCheck;

  bool isStale(Clock clock, Duration ttl) => clock.monoMs() - lastBeatMono > ttl.inMilliseconds;

  void beat(Clock clock) {
    lastBeat = clock.wallMs();
    lastBeatMono = clock.monoMs();
    staleNotified = false;
  }

  /// Lock of a game session.
  bool get isPlay => info.action == 'play';

  /// Public view (without the token), always a copy.
  LockHolder holder(Clock clock, Duration ttl) => LockHolder(
    memberId: memberId,
    name: name,
    since: since,
    lastBeat: lastBeat,
    stale: isStale(clock, ttl),
    // without the LAN address: only the DNS needs it and it never leaves
    // the hub
    info: LockInfo.fromJson(info.public().toJson()),
    ip: ip,
    portCheck: portCheck,
  );

  Map<String, Object?> toJson() => {
    'token': token,
    'memberId': memberId,
    'name': name,
    'since': since,
    'lastBeat': lastBeat,
    'info': info.toJson(),
    'ip': ?ip,
    // already unresponsive: it stays so after a hub restart
    if (staleNotified) 'stale': true,
  };
}

/// A generation read from disk, with the push that created it.
typedef StoredGeneration = ({Generation gen, String? pushId});

/// In-memory state of a space.
final class SpaceState {
  SpaceState(this.meta, this.dir);

  SpaceMeta meta;
  final String dir;

  /// Serializes the operations that change head and generations.
  final mutex = Mutex();

  /// Serializes writes of lock.json.
  final lockIo = Mutex();

  int headN = 0;
  String headDigest = emptyDigest;
  Manifest headManifest = Manifest.empty;
  GenerationSummary? headSummary;

  /// Push that created the head (to make a commit idempotent whose response
  /// was lost after the head moved).
  String? headPushId;

  /// Summaries of the generations present, by number.
  final summaries = SplayTreeMap<int, GenerationSummary>();

  LockState? lock;
  bool deleted = false;

  String get id => meta.id;
  String get generationsDir => '$dir/generations';
  String genPath(int n) => '$generationsDir/$n.json';
}

enum PushStatus { open, committed }

/// Push session (`pushes/<id>.json`).
final class PushSession {
  PushSession({
    required this.id,
    required this.space,
    required this.memberId,
    required this.author,
    required this.lockToken,
    required this.parent,
    required this.parentDigest,
    required this.message,
    required this.kind,
    required this.createdAt,
    required this.lastActivity,
    this.manifest,
    this.status = PushStatus.open,
    this.result,
    this.damaged = const [],
  }) : sizes = manifest == null ? const {} : blobSizes(manifest);

  factory PushSession.fromJson(Object? j, Clock clock) {
    if (j is! Map<String, Object?>) throw const FormatException('push: expected an object');
    final status = j['status'] == 'committed' ? PushStatus.committed : PushStatus.open;
    String s(String k) => j[k] is String ? j[k]! as String : throw FormatException('push: $k');
    int i(String k) => j[k] is int ? j[k]! as int : throw FormatException('push: $k');
    return PushSession(
      id: s('id'),
      space: s('space'),
      memberId: s('memberId'),
      author: s('author'),
      lockToken: j['lockToken'] as String? ?? '',
      parent: j['parent'] as int? ?? 0,
      parentDigest: j['parentDigest'] as String? ?? '',
      message: j['message'] as String? ?? '',
      kind: j['kind'] == null ? GenerationKind.push : GenerationKind.parse(j['kind']),
      createdAt: i('createdAt'),
      // after a restart the inactivity starts over from now
      lastActivity: clock.monoMs(),
      manifest: status == PushStatus.open ? Manifest.fromJson(j['manifest']) : null,
      status: status,
      result: j['result'] == null ? null : GenerationSummary.fromJson(j['result']),
      damaged: [
        for (final d in (j['damaged'] as List<Object?>? ?? const [])) DamagedFile.fromJson(d),
      ],
    );
  }

  final String id;
  final String space;
  final String memberId;
  final String author;
  final String lockToken;
  final int parent;
  final String parentDigest;
  final String message;
  final GenerationKind kind;
  final int createdAt;

  /// Last activity (monotonic time).
  int lastActivity;

  /// The proposed manifest; null after the commit (it lives in the generation).
  Manifest? manifest;

  /// Declared size of each blob of the manifest; empty after the commit.
  /// It has an entry for every block of the world (twenty thousand for an
  /// 8 GB world) and a committed session stays in memory for hours: keeping
  /// it full exhausted the hub's memory after a few dozen saves.
  Map<String, int> sizes;
  PushStatus status;
  GenerationSummary? result;

  /// Files reported as damaged by the client (B-GEN-11), saved in the
  /// generation at commit.
  final List<DamagedFile> damaged;

  void touch(Clock clock) => lastActivity = clock.monoMs();

  Map<String, Object?> toJson() => {
    'id': id,
    'space': space,
    'memberId': memberId,
    'author': author,
    'lockToken': lockToken,
    'parent': parent,
    'parentDigest': parentDigest,
    'message': message,
    'kind': kind.name,
    'createdAt': createdAt,
    'status': status.name,
    if (manifest != null) 'manifest': manifest!.toJson(),
    if (result != null) 'result': result!.toJson(),
    if (damaged.isNotEmpty) 'damaged': [for (final d in damaged) d.toJson()],
  };
}

/// Size of every blob of [m]. Throws [ApiError] `bad_request` if the same
/// hash is declared with two sizes.
Map<String, int> blobSizes(Manifest m) {
  final out = <String, int>{};
  void add(String h, int size, String path) {
    final prev = out[h];
    if (prev != null && prev != size) {
      throw ApiError(
        ErrorCode.badRequest,
        'blob $h declared with two sizes ($prev and $size)',
        details: {'path': path},
      );
    }
    out[h] = size;
  }

  for (final e in m.files.entries) {
    final chunks = e.value.chunks;
    if (chunks == null) {
      add(e.value.h, e.value.size, e.key);
    } else {
      for (final c in chunks) {
        add(c.h, c.size, e.key);
      }
    }
  }
  return out;
}
