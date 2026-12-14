// Identity of the caller. The ZeroTier network is the authentication: the
// socket's source address (never forwarded headers) is resolved to a member
// through ZTNET. Admins come from MINESYNC_ADMINS and from the roles in
// members.json.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ms_protocol/ms_protocol.dart' show MemberInfo, MemberRole;

import 'clock.dart';
import 'jsonfile.dart';
import 'mutex.dart';

/// A member of the network.
final class Identity {
  const Identity(this.id, this.name);

  /// ZeroTier node id (or a development id).
  final String id;
  final String name;

  @override
  bool operator ==(Object other) => other is Identity && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => '$name ($id)';
}

/// Resolves the source address to a member; null = unknown. [local] is the
/// address of the listening socket that accepted the connection: only
/// [DevUsersResolver] uses it.
abstract interface class IdentityResolver {
  Future<Identity?> resolve(InternetAddress remote, {InternetAddress? local});
}

/// Canonical form of an address: IPv4 mapped into IPv6 (`::ffff:a.b.c.d`,
/// typical of a socket listening on `::`) turns back into IPv4.
String canonicalIp(InternetAddress a) {
  final s = a.address.toLowerCase();
  if (s.startsWith('::ffff:') && s.contains('.')) return s.substring(7);
  return s;
}

/// True if the address is loopback (including mapped IPv4).
bool isLoopback(InternetAddress a) {
  if (a.isLoopback) return true;
  final s = canonicalIp(a);
  return s.startsWith('127.') || s == '::1';
}

/// Fixed address -> member map (tests, static configurations).
final class StaticResolver implements IdentityResolver {
  StaticResolver(Map<String, Identity> byIp) : byIp = Map.of(byIp);

  /// Mutable by tests.
  final Map<String, Identity> byIp;

  @override
  Future<Identity?> resolve(InternetAddress remote, {InternetAddress? local}) async =>
      byIp[canonicalIp(remote)];
}

/// Development identity (MINESYNC_DEV_USER): valid only for callers on
/// loopback; anyone else stays unknown.
final class DevResolver implements IdentityResolver {
  const DevResolver(this.name);
  final String name;

  @override
  Future<Identity?> resolve(InternetAddress remote, {InternetAddress? local}) async =>
      isLoopback(remote) ? devIdentity(name) : null;
}

/// Development identity for [name]: id `dev-<lowercase name>`.
Identity devIdentity(String name) => Identity('dev-${name.toLowerCase()}', name);

/// Several development identities (MINESYNC_DEV_USERS): the player depends
/// on the loopback address the client connected to, because on Linux the
/// source of a connection to 127.0.0.2 stays 127.0.0.1. Valid only if the
/// caller is on loopback too; anyone else stays unknown.
final class DevUsersResolver implements IdentityResolver {
  /// [byLocal]: canonical local address -> name.
  DevUsersResolver(Map<String, String> byLocal)
    : _byLocal = {for (final e in byLocal.entries) e.key: devIdentity(e.value)};
  final Map<String, Identity> _byLocal;

  @override
  Future<Identity?> resolve(InternetAddress remote, {InternetAddress? local}) async {
    if (local == null || !isLoopback(remote) || !isLoopback(local)) return null;
    return _byLocal[canonicalIp(local)];
  }
}

/// Tries the resolvers in order; the first to recognize the address wins.
final class ChainResolver implements IdentityResolver {
  const ChainResolver(this.resolvers);
  final List<IdentityResolver> resolvers;

  @override
  Future<Identity?> resolve(InternetAddress remote, {InternetAddress? local}) async {
    for (final r in resolvers) {
      final id = await r.resolve(remote, local: local);
      if (id != null) return id;
    }
    return null;
  }
}

/// Member list: IP address -> identity.
typedef MemberFetch = Future<Map<String, Identity>> Function();

/// A member as ZTNET lists it (even if not authorized).
final class ZtMember {
  const ZtMember({
    required this.id,
    required this.name,
    required this.authorized,
    this.ips = const [],
  });

  /// Node id, lowercase.
  final String id;

  /// Name in ZTNET; empty if it has none.
  final String name;
  final bool authorized;
  final List<String> ips;

  Identity get identity => Identity(id, name.isEmpty ? id : name);
}

/// ZTNET resolver with a cache. The first request waits for the list; after
/// that it always answers from the cache and a single refresh at a time runs
/// in the background every [ttl]. With ZTNET unreachable, already known
/// members stay recognized for [grace] (<= 0 = no limit); a removed member
/// disappears only after a successful refresh. [ttl] and [grace] can be
/// changed while running (Admin > Members).
final class ZtnetResolver implements IdentityResolver {
  /// Resolver from an address -> identity list (all authorized).
  factory ZtnetResolver(
    MemberFetch fetch, {
    required Clock clock,
    Duration ttl = const Duration(seconds: 30),
    Duration grace = const Duration(hours: 24),
    Duration retryEvery = const Duration(seconds: 5),
    void Function(String)? log,
  }) => ZtnetResolver.roster(
    () async {
      final byId = <String, (Identity, List<String>)>{};
      for (final e in (await fetch()).entries) {
        final cur = byId[e.value.id];
        byId[e.value.id] = (e.value, [...?cur?.$2, e.key]);
      }
      return [
        for (final v in byId.values)
          ZtMember(id: v.$1.id, name: v.$1.name, authorized: true, ips: v.$2),
      ];
    },
    clock: clock,
    ttl: ttl,
    grace: grace,
    retryEvery: retryEvery,
    log: log,
  );

  /// Resolver from the full list of ZTNET members.
  ZtnetResolver.roster(
    this._fetch, {
    required Clock clock,
    this.ttl = const Duration(seconds: 30),
    this.grace = const Duration(hours: 24),
    this.retryEvery = const Duration(seconds: 5),
    this.log,
  }) : _clock = clock;

  /// Resolver that reads the members from the ZTNET API.
  factory ZtnetResolver.http({
    required String url,
    required String token,
    required String networkId,
    required Clock clock,
    void Function(String)? log,
  }) {
    final base = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    Future<List<ZtMember>> fetch() async {
      final req = await client.getUrl(Uri.parse('$base/api/v1/network/$networkId/member'));
      req.headers.set('x-ztnet-auth', token);
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw HttpException('ZTNET HTTP ${res.statusCode}');
      }
      final bytes = <int>[];
      await for (final c in res.timeout(const Duration(seconds: 8))) {
        bytes.addAll(c);
        if (bytes.length > 8 << 20) throw const HttpException('ZTNET: risposta troppo grande');
      }
      return parseZtnetRoster(jsonDecode(utf8.decode(bytes)));
    }

    return ZtnetResolver.roster(fetch, clock: clock, log: log);
  }

  final Future<List<ZtMember>> Function() _fetch;
  final Clock _clock;
  Duration ttl;
  Duration grace;
  final Duration retryEvery;
  final void Function(String)? log;

  /// Called on every ok <-> error transition (`ztnet` event).
  void Function(bool down, String? error)? onChange;

  Map<String, Identity> _byIp = const {};
  List<ZtMember>? _roster;
  int? _fetchedAt;
  int? _lastTry;
  Future<void>? _refreshing;
  bool _down = false;

  /// ZTNET is not responding (the last refresh failed).
  bool get down => _down;

  /// Refreshes attempted (for tests).
  int fetches = 0;

  /// Last successful refresh (wall clock).
  int? lastRefresh;

  /// Last error, even after it recovered, and when.
  String? lastError;
  int? lastErrorAt;

  /// The last full list received (null until one arrives).
  List<ZtMember>? get roster => _roster;

  /// Authorized members in the last list.
  int get authorizedCount => _roster?.where((m) => m.authorized).length ?? 0;

  @override
  Future<Identity?> resolve(InternetAddress remote, {InternetAddress? local}) async {
    final fetched = _fetchedAt;
    if (fetched == null) {
      await _refresh();
    } else if (_clock.monoMs() - fetched > ttl.inMilliseconds) {
      unawaited(_refresh());
    }
    final at = _fetchedAt;
    if (at == null) return null;
    if (grace > Duration.zero && _clock.monoMs() - at > grace.inMilliseconds) return null;
    return _byIp[canonicalIp(remote)];
  }

  /// An immediate refresh ("Check now"), merged with the one in progress.
  Future<void> refreshNow() {
    final running = _refreshing;
    if (running != null) return running;
    _lastTry = null;
    return _refresh();
  }

  Future<void> _refresh() {
    final running = _refreshing;
    if (running != null) return running;
    final last = _lastTry;
    if (last != null && _clock.monoMs() - last < retryEvery.inMilliseconds) {
      return Future.value();
    }
    _lastTry = _clock.monoMs();
    fetches++;
    final f = _doRefresh();
    _refreshing = f;
    return f.whenComplete(() => _refreshing = null);
  }

  Future<void> _doRefresh() async {
    try {
      final fresh = await _fetch();
      final byIp = <String, Identity>{};
      for (final m in fresh) {
        if (!m.authorized) continue;
        for (final ip in m.ips) {
          byIp[ip.toLowerCase()] = m.identity;
        }
      }
      final was = _down;
      if (was) log?.call('ztnet: reachable again (${byIp.length} addresses)');
      _byIp = byIp;
      _roster = List.unmodifiable(fresh);
      _fetchedAt = _clock.monoMs();
      lastRefresh = _clock.wallMs();
      _down = false;
      if (was) onChange?.call(false, null);
    } catch (e) {
      final msg = '$e';
      lastError = msg.length > 300 ? msg.substring(0, 300) : msg;
      lastErrorAt = _clock.wallMs();
      if (!_down) {
        log?.call('ztnet: unreachable ($e), staying on the ${_byIp.length} known addresses');
        _down = true;
        onChange?.call(true, lastError);
      }
    }
  }
}

/// The first [ZtnetResolver] inside [r] (also in a chain), or null.
ZtnetResolver? findZtnet(IdentityResolver r) => switch (r) {
  final ZtnetResolver z => z,
  final ChainResolver c => c.resolvers.map(findZtnet).nonNulls.firstOrNull,
  _ => null,
};

/// Decodes the ZTNET member list, including unauthorized members.
List<ZtMember> parseZtnetRoster(Object? json) {
  if (json is! List<Object?>) throw const FormatException('ZTNET: attesa una lista di membri');
  final out = <ZtMember>[];
  for (final m in json) {
    if (m is! Map<String, Object?>) continue;
    var id = (m['id'] as String? ?? '').toLowerCase();
    if (id.isEmpty) id = (m['address'] as String? ?? '').toLowerCase();
    if (id.isEmpty) continue;
    out.add(
      ZtMember(
        id: id,
        name: (m['name'] as String? ?? '').trim(),
        authorized: m['authorized'] != false,
        ips: [
          for (final ip in (m['ipAssignments'] as List<Object?>? ?? const []))
            if (ip is String && ip.isNotEmpty) ip.toLowerCase(),
        ],
      ),
    );
  }
  return out;
}

/// Decodes the ZTNET member list: only authorized members, each assigned
/// address leads to the identity (node id, name or id if nameless).
Map<String, Identity> parseZtnetMembers(Object? json) => {
  for (final m in parseZtnetRoster(json))
    if (m.authorized)
      for (final ip in m.ips) ip: m.identity,
};

/// Role of a member.
enum Role { member, admin }

/// Registry of the members seen (members.json) and the admin rule.
final class Members {
  Members(
    this.path, {
    Iterable<String> admins = const [],
    required Clock clock,
    void Function(String)? log,
  }) : _admins = {for (final a in admins) a.trim().toLowerCase()}..remove(''),
       _clock = clock,
       _log = log ?? ((_) {});

  final String path;
  final void Function(String) _log;

  /// The last write failed (disk full, EIO): it is retried on the next
  /// change and [setRole] reports it to the caller.
  Object? _writeError;
  final Set<String> _admins;
  final Clock _clock;
  final _records = <String, Map<String, Object?>>{};
  final _io = Mutex();
  bool _dirty = false;
  Future<void>? _pending;

  /// How often a mere "last seen" is saved.
  static const _seenEvery = Duration(minutes: 10);

  Future<void> load() async {
    final j = await tryReadJsonFile(path);
    final m = j is Map<String, Object?> ? j['members'] : null;
    if (m is Map<String, Object?>) {
      for (final e in m.entries) {
        if (e.value is Map<String, Object?>) {
          _records[e.key] = Map.of(e.value! as Map<String, Object?>);
        }
      }
    }
  }

  bool isAdmin(Identity who) =>
      fromConfig(who.id, who.name) || _records[who.id]?['role'] == Role.admin.name;

  /// Admins from MINESYNC_ADMINS (name or node id, case-insensitive).
  bool fromConfig(String id, String name) =>
      _admins.contains(name.toLowerCase()) || _admins.contains(id.toLowerCase());

  /// MINESYNC_ADMINS as configured (lowercase).
  List<String> get configAdmins => _admins.toList();

  /// Changes the role of [id] and saves it right away. A member listed by
  /// ZTNET but never seen by the hub is registered with [name].
  Future<void> setRole(String id, String name, Role role) async {
    final r = _records.putIfAbsent(id, () => {'name': name});
    r['role'] = role.name;
    _schedule();
    await flush();
    final e = _writeError;
    if (e != null) throw FileSystemException('members not saved: $e', path);
  }

  /// Records that [who] made a request. New members and name changes are
  /// saved right away, the rest at most every ten minutes.
  void seen(Identity who) {
    final now = _clock.wallMs();
    final r = _records[who.id];
    if (r == null) {
      _records[who.id] = {
        'name': who.name,
        'role': Role.member.name,
        'firstSeen': now,
        'lastSeen': now,
      };
    } else {
      final last = r['lastSeen'];
      final changed = r['name'] != who.name;
      if (!changed && last is int && now - last < _seenEvery.inMilliseconds) return;
      r['name'] = who.name;
      r['lastSeen'] = now;
    }
    _schedule();
  }

  void _schedule() {
    _dirty = true;
    _pending ??= _io.run(() async {
      _pending = null;
      if (!_dirty) return;
      _dirty = false;
      try {
        await writeJsonAtomic(path, {'members': _records}, mode: 0x180);
        if (_writeError != null) _log('hub: members.json saved again');
        _writeError = null;
      } on Object catch (e) {
        // never an unhandled error: with a full disk the hub would exit and
        // restart in a loop. The data stays in memory and is retried.
        if (_writeError == null) _log('hub: members.json not saved: $e');
        _writeError = e;
        _dirty = true;
      }
    });
  }

  /// Waits for the write in progress (shutdown, tests).
  Future<void> flush() async {
    await _pending;
    await _io.run(() {});
  }

  Map<String, Map<String, Object?>> get records => Map.unmodifiable(_records);

  /// The members seen merged with the ZTNET list [roster] (including
  /// unauthorized ones). Order: admins, then most recently seen, then by name.
  List<MemberInfo> list(List<ZtMember>? roster) {
    final byId = {for (final z in roster ?? const <ZtMember>[]) z.id: z};
    final out = <MemberInfo>[];
    MemberInfo info(String id, String name, int? lastSeen) {
      final z = byId[id];
      final admin = isAdmin(Identity(id, name));
      return MemberInfo(
        id: id,
        name: name,
        role: admin ? MemberRole.admin : MemberRole.member,
        ip: z?.ips.firstOrNull,
        lastSeen: lastSeen,
        fromConfig: fromConfig(id, name),
        // with the ZTNET list in hand, whoever is not on it (or not
        // authorized) cannot get in
        authorized: roster == null || (z?.authorized ?? false),
      );
    }

    for (final e in _records.entries) {
      final z = byId[e.key];
      final name = z != null && z.name.isNotEmpty ? z.name : (e.value['name'] as String? ?? '');
      final last = e.value['lastSeen'];
      out.add(info(e.key, name, last is int ? last : null));
    }
    for (final z in byId.values) {
      if (_records.containsKey(z.id)) continue;
      out.add(info(z.id, z.name, null));
    }
    out.sort((a, b) {
      if (a.role != b.role) return a.role == MemberRole.admin ? -1 : 1;
      final la = a.lastSeen ?? -1, lb = b.lastSeen ?? -1;
      if (la != lb) return lb.compareTo(la);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }
}
