// Admin area of the hub: settings sections (all applied live), members and
// roles, ZTNET state, system information, disk usage and cleanup. Telegram
// settings live in telegram.dart because the token must never leave the hub.
import 'exclusions.dart';
import 'json.dart';
import 'models.dart';

/// Bytes in a GiB, written as a product: `1 << 30` is fine on the web too,
/// but `n << 30` is not (32-bit shifts in JavaScript).
const gibBytes = 1024 * 1024 * 1024;

/// Sections of `GET /settings`, in the order of the Admin area.
const List<String> settingsSections = [
  'general',
  'members',
  'history',
  'disk',
  'sessions',
  'protection',
  'exclusions',
  'stats',
];

/// Sections a space can override (`PATCH /spaces/{id}` `overrides`).
const List<String> overridableSettingsSections = ['sessions', 'history', 'protection'];

/// Default language of the messages.
const List<String> hubLanguages = ['auto', 'it', 'en'];

/// «Admin › General».
final class GeneralSettings {
  const GeneralSettings({this.name = 'MineSync', this.language = 'auto'});

  factory GeneralSettings.fromJson(Object? j) {
    final m = obj(j, 'general');
    return GeneralSettings(name: str(m, 'name'), language: str(m, 'language'));
  }

  /// Hub name, 1–40 characters with no control characters.
  final String name;

  /// `auto` (browser or app language), `it`, `en`.
  final String language;

  Map<String, Object?> toJson() => {'name': name, 'language': language};
}

/// «Admin › Access and members».
final class MembersSettings {
  const MembersSettings({this.trustHours = 24, this.refreshSeconds = 30});

  factory MembersSettings.fromJson(Object? j) {
    final m = obj(j, 'members');
    return MembersSettings(
      trustHours: integer(m, 'trustHours'),
      refreshSeconds: integer(m, 'refreshSeconds'),
    );
  }

  /// For how many hours already known members stay recognized with ZTNET
  /// unreachable; 0 = always (0–8760).
  final int trustHours;

  /// Every how many seconds the list is re-read from ZTNET (10–3600).
  final int refreshSeconds;

  Map<String, Object?> toJson() => {'trustHours': trustHours, 'refreshSeconds': refreshSeconds};
}

/// «Admin › History and disk» (automatic retention, B-RET).
final class HistorySettings {
  const HistorySettings({this.keepLast = 30, this.keepHours = 24, this.keepDays = 7});

  factory HistorySettings.fromJson(Object? j) {
    final m = obj(j, 'history');
    return HistorySettings(
      keepLast: integer(m, 'keepLast'),
      keepHours: integer(m, 'keepHours'),
      keepDays: integer(m, 'keepDays'),
    );
  }

  final int keepLast;
  final int keepHours;
  final int keepDays;

  Map<String, Object?> toJson() => {
    'keepLast': keepLast,
    'keepHours': keepHours,
    'keepDays': keepDays,
  };
}

/// «Admin › History and disk»: the threshold is the higher of the two values.
final class DiskSettings {
  const DiskSettings({this.minFreeGiB = 1, this.minFreePercent = 2});

  factory DiskSettings.fromJson(Object? j) {
    final m = obj(j, 'disk');
    return DiskSettings(
      minFreeGiB: integer(m, 'minFreeGiB'),
      minFreePercent: integer(m, 'minFreePercent'),
    );
  }

  /// 0–100000.
  final int minFreeGiB;

  /// 0–50.
  final int minFreePercent;

  /// Threshold in bytes for a disk of [total] bytes.
  int thresholdFor(int total) {
    // multiplication, not `<< 30`: in web compiled to JavaScript shifts are
    // 32-bit and from 4 GiB up they would give a wrong number
    final a = minFreeGiB * gibBytes;
    final b = total <= 0 ? 0 : total ~/ 100 * minFreePercent;
    return a > b ? a : b;
  }

  Map<String, Object?> toJson() => {'minFreeGiB': minFreeGiB, 'minFreePercent': minFreePercent};
}

/// «Admin › Game sessions» (default for all servers; overridable).
final class SessionSettings {
  const SessionSettings({
    this.autosaveMinutes = 5,
    this.autostop = true,
    this.autostopMinutes = 30,
    this.crashRestarts = 2,
    this.portTest = true,
  });

  factory SessionSettings.fromJson(Object? j) {
    final m = obj(j, 'sessions');
    return SessionSettings(
      autosaveMinutes: integer(m, 'autosaveMinutes'),
      autostop: boolean(m, 'autostop'),
      autostopMinutes: integer(m, 'autostopMinutes'),
      crashRestarts: integer(m, 'crashRestarts'),
      portTest: boolean(m, 'portTest'),
    );
  }

  /// 1–1440.
  final int autosaveMinutes;
  final bool autostop;

  /// Minutes without players before shutdown, 1–1440.
  final int autostopMinutes;

  /// 0–10.
  final int crashRestarts;

  /// The hub probes the host's game port.
  final bool portTest;

  Map<String, Object?> toJson() => {
    'autosaveMinutes': autosaveMinutes,
    'autostop': autostop,
    'autostopMinutes': autostopMinutes,
    'crashRestarts': crashRestarts,
    'portTest': portTest,
  };
}

/// «Admin › Protection» (B-GUARD): the same threshold applies to the hub and
/// to the confirmation in the client.
final class ProtectionSettings {
  const ProtectionSettings({this.massDeleteRatio = 0.5, this.massDeleteMinFiles = 20});

  factory ProtectionSettings.fromJson(Object? j) {
    final m = obj(j, 'protection');
    return ProtectionSettings(
      massDeleteRatio: number(m, 'massDeleteRatio'),
      massDeleteMinFiles: integer(m, 'massDeleteMinFiles'),
    );
  }

  /// Share of removed files beyond which the push is rejected, in (0, 1].
  final double massDeleteRatio;
  final int massDeleteMinFiles;

  Map<String, Object?> toJson() => {
    'massDeleteRatio': massDeleteRatio,
    'massDeleteMinFiles': massDeleteMinFiles,
  };
}

/// «Admin › Exclusions»: default exclusions per profile. Spaces inherit them live; the
/// system patterns ([systemExclusions]) are not part of them.
final class ExclusionSettings {
  const ExclusionSettings({required this.minecraft, required this.generic});

  factory ExclusionSettings.fromJson(Object? j) {
    final m = obj(j, 'exclusions');
    return ExclusionSettings(minecraft: strings(m, 'minecraft'), generic: strings(m, 'generic'));
  }

  /// The factory values.
  static const ExclusionSettings defaults = ExclusionSettings(
    minecraft: minecraftExclusions,
    generic: genericExclusions,
  );

  final List<String> minecraft;
  final List<String> generic;

  List<String> of(Profile p) => switch (p) {
    Profile.minecraft => minecraft,
    Profile.generic => generic,
  };

  Map<String, Object?> toJson() => {'minecraft': minecraft, 'generic': generic};
}

/// «Admin › Statistics».
final class StatsSettings {
  const StatsSettings({this.sessionsKept = 40});

  factory StatsSettings.fromJson(Object? j) {
    final m = obj(j, 'stats');
    return StatsSettings(sessionsKept: integer(m, 'sessionsKept'));
  }

  /// Sessions kept per server, 1–1000.
  final int sessionsKept;

  Map<String, Object?> toJson() => {'sessionsKept': sessionsKept};
}

/// All the sections.
final class SettingsSections {
  const SettingsSections({
    this.general = const GeneralSettings(),
    this.members = const MembersSettings(),
    this.history = const HistorySettings(),
    this.disk = const DiskSettings(),
    this.sessions = const SessionSettings(),
    this.protection = const ProtectionSettings(),
    this.exclusions = ExclusionSettings.defaults,
    this.stats = const StatsSettings(),
  });

  factory SettingsSections.fromJson(Object? j) {
    final m = obj(j, 'sections');
    return SettingsSections(
      general: GeneralSettings.fromJson(m['general']),
      members: MembersSettings.fromJson(m['members']),
      history: HistorySettings.fromJson(m['history']),
      disk: DiskSettings.fromJson(m['disk']),
      sessions: SessionSettings.fromJson(m['sessions']),
      protection: ProtectionSettings.fromJson(m['protection']),
      exclusions: ExclusionSettings.fromJson(m['exclusions']),
      stats: StatsSettings.fromJson(m['stats']),
    );
  }

  final GeneralSettings general;
  final MembersSettings members;
  final HistorySettings history;
  final DiskSettings disk;
  final SessionSettings sessions;
  final ProtectionSettings protection;
  final ExclusionSettings exclusions;
  final StatsSettings stats;

  Map<String, Object?> toJson() => {
    'general': general.toJson(),
    'members': members.toJson(),
    'history': history.toJson(),
    'disk': disk.toJson(),
    'sessions': sessions.toJson(),
    'protection': protection.toJson(),
    'exclusions': exclusions.toJson(),
    'stats': stats.toJson(),
  };
}

/// Who last changed the settings («Last change: …»).
final class SettingsChange {
  const SettingsChange({
    required this.by,
    required this.byId,
    required this.at,
    required this.section,
  });

  factory SettingsChange.fromJson(Object? j) {
    final m = obj(j, 'changed');
    return SettingsChange(
      by: str(m, 'by'),
      byId: str(m, 'byId'),
      at: integer(m, 'at'),
      section: str(m, 'section'),
    );
  }

  final String by;
  final String byId;
  final int at;

  /// Section changed (`telegram` included).
  final String section;

  Map<String, Object?> toJson() => {'by': by, 'byId': byId, 'at': at, 'section': section};
}

/// `GET /settings` and response of `PATCH /settings/{section}`.
final class HubSettings {
  const HubSettings({
    required this.sections,
    this.defaults = const SettingsSections(),
    this.changed,
  });

  factory HubSettings.fromJson(Object? j) {
    final m = obj(j, 'settings');
    return HubSettings(
      sections: SettingsSections.fromJson(m['sections']),
      defaults: SettingsSections.fromJson(m['defaults']),
      changed: m['changed'] == null ? null : SettingsChange.fromJson(m['changed']),
    );
  }

  /// Values in use.
  final SettingsSections sections;

  /// Factory values («Default: …», «Restore»).
  final SettingsSections defaults;
  final SettingsChange? changed;

  Map<String, Object?> toJson() => {
    'sections': sections.toJson(),
    'defaults': defaults.toJson(),
    if (changed != null) 'changed': changed!.toJson(),
  };
}

/// Values of the sections a space can override (effective or inherited, see
/// [SpaceDetails]).
final class SpaceSettings {
  const SpaceSettings({
    this.sessions = const SessionSettings(),
    this.history = const HistorySettings(),
    this.protection = const ProtectionSettings(),
  });

  factory SpaceSettings.fromJson(Object? j) {
    final m = obj(j, 'settings');
    // a missing section gets the factory defaults (a hub that does not know
    // it yet); the fields of a present section stay required
    return SpaceSettings(
      sessions: m['sessions'] == null
          ? const SessionSettings()
          : SessionSettings.fromJson(m['sessions']),
      history: m['history'] == null
          ? const HistorySettings()
          : HistorySettings.fromJson(m['history']),
      protection: m['protection'] == null
          ? const ProtectionSettings()
          : ProtectionSettings.fromJson(m['protection']),
    );
  }

  final SessionSettings sessions;
  final HistorySettings history;
  final ProtectionSettings protection;

  Map<String, Object?> toJson() => {
    'sessions': sessions.toJson(),
    'history': history.toJson(),
    'protection': protection.toJson(),
  };
}

// ---------------------------------------------------------------- members

enum MemberRole {
  member,
  admin;

  static MemberRole parse(Object? v) => enumOf(values, v, 'role');
}

/// A member seen by the hub or listed by ZTNET.
final class MemberInfo {
  const MemberInfo({
    required this.id,
    required this.name,
    required this.role,
    this.ip,
    this.lastSeen,
    this.fromConfig = false,
    this.authorized = true,
  });

  factory MemberInfo.fromJson(Object? j) {
    final m = obj(j, 'member');
    return MemberInfo(
      id: str(m, 'id'),
      name: str(m, 'name'),
      role: MemberRole.parse(m['role']),
      ip: optStr(m, 'ip'),
      lastSeen: optInt(m, 'lastSeen'),
      fromConfig: optBool(m, 'fromConfig') ?? false,
      authorized: optBool(m, 'authorized') ?? true,
    );
  }

  /// ZeroTier node id.
  final String id;

  /// Name in ZTNET; empty if it has none.
  final String name;
  final MemberRole role;

  /// First address assigned on the private network.
  final String? ip;

  /// Last request to the hub; null = never.
  final int? lastSeen;

  /// Admin from MINESYNC_ADMINS: cannot be demoted from the UI.
  final bool fromConfig;

  /// Authorized in ZTNET; an unauthorized member does not get in.
  final bool authorized;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'role': role.name,
    if (ip != null) 'ip': ip,
    if (lastSeen != null) 'lastSeen': lastSeen,
    'fromConfig': fromConfig,
    'authorized': authorized,
  };
}

enum ZtnetState {
  ok,
  error,

  /// ZTNET not configured (only MINESYNC_DEV_USER or nobody).
  off;

  static ZtnetState parse(Object? v) => enumOf(values, v, 'ZTNET state');
}

/// State of the connection to ZTNET. URL in clear, token and network only
/// with the last 4 digits.
final class ZtnetStatus {
  const ZtnetStatus({
    required this.state,
    this.members = 0,
    this.lastRefresh,
    this.lastError,
    this.lastErrorAt,
    this.url,
    this.tokenHint,
    this.networkHint,
  });

  factory ZtnetStatus.fromJson(Object? j) {
    final m = obj(j, 'ztnet');
    return ZtnetStatus(
      state: ZtnetState.parse(m['state']),
      members: optInt(m, 'members') ?? 0,
      lastRefresh: optInt(m, 'lastRefresh'),
      lastError: optStr(m, 'lastError'),
      lastErrorAt: optInt(m, 'lastErrorAt'),
      url: optStr(m, 'url'),
      tokenHint: optStr(m, 'tokenHint'),
      networkHint: optStr(m, 'networkHint'),
    );
  }

  final ZtnetState state;

  /// Members authorized in the last list.
  final int members;

  /// Last successful update.
  final int? lastRefresh;

  /// Last error (even if it has since recovered) and when.
  final String? lastError;
  final int? lastErrorAt;
  final String? url;
  final String? tokenHint;
  final String? networkHint;

  Map<String, Object?> toJson() => {
    'state': state.name,
    'members': members,
    if (lastRefresh != null) 'lastRefresh': lastRefresh,
    if (lastError != null) 'lastError': lastError,
    if (lastErrorAt != null) 'lastErrorAt': lastErrorAt,
    if (url != null) 'url': url,
    if (tokenHint != null) 'tokenHint': tokenHint,
    if (networkHint != null) 'networkHint': networkHint,
  };
}

/// `GET /members`.
final class MemberList {
  const MemberList({required this.members, required this.ztnet});

  factory MemberList.fromJson(Object? j) {
    final m = obj(j, 'members');
    return MemberList(
      members: listOf(m, 'members', MemberInfo.fromJson),
      ztnet: ZtnetStatus.fromJson(m['ztnet']),
    );
  }

  final List<MemberInfo> members;
  final ZtnetStatus ztnet;

  Map<String, Object?> toJson() => {
    'members': [for (final x in members) x.toJson()],
    'ztnet': ztnet.toJson(),
  };
}

// ---------------------------------------------------------------- system

/// Built-in DNS (MINESYNC_DNS_ZONE, MINESYNC_DNS_ADDR).
final class DnsStatus {
  const DnsStatus({required this.on, this.zone, this.addr, this.error});

  factory DnsStatus.fromJson(Object? j) {
    final m = obj(j, 'dns');
    return DnsStatus(
      on: boolean(m, 'on'),
      zone: optStr(m, 'zone'),
      addr: optStr(m, 'addr'),
      error: optStr(m, 'error'),
    );
  }

  /// The DNS server answers.
  final bool on;
  final String? zone;
  final String? addr;

  /// Why it did not start (e.g. port in use).
  final String? error;

  Map<String, Object?> toJson() => {
    'on': on,
    if (zone != null) 'zone': zone,
    if (addr != null) 'addr': addr,
    if (error != null) 'error': error,
  };
}

/// A platform with automatic update published on /dl.
final class UpdateChannel {
  const UpdateChannel({required this.platform, required this.version, required this.signed});

  factory UpdateChannel.fromJson(Object? j) {
    final m = obj(j, 'update');
    return UpdateChannel(
      platform: str(m, 'platform'),
      version: str(m, 'version'),
      signed: boolean(m, 'signed'),
    );
  }

  /// E.g. `linux-x64`, `windows-x64`, `macos-arm64`.
  final String platform;
  final String version;

  /// `manifest.json.sig` is next to the manifest.
  final bool signed;

  Map<String, Object?> toJson() => {'platform': platform, 'version': version, 'signed': signed};
}

/// `GET /system` (admin): read-only values, almost all from environment
/// variables («set at start»).
final class SystemInfo {
  const SystemInfo({
    required this.version,
    required this.startedAt,
    required this.time,
    required this.disk,
    required this.http,
    required this.dns,
    required this.dataDir,
    this.build,
    this.allowedHosts = const [],
    this.admins = const [],
    this.minFreeEnv,
    this.dlDir,
    this.updates = const [],
    this.timeZone,
    this.webDir,
    this.webBuild,
  });

  factory SystemInfo.fromJson(Object? j) {
    final m = obj(j, 'system');
    return SystemInfo(
      version: str(m, 'version'),
      build: optStr(m, 'build'),
      startedAt: integer(m, 'startedAt'),
      time: integer(m, 'time'),
      disk: DiskInfo.fromJson(m['disk']),
      http: str(m, 'http'),
      dns: DnsStatus.fromJson(m['dns']),
      dataDir: str(m, 'dataDir'),
      allowedHosts: strings(m, 'allowedHosts'),
      admins: strings(m, 'admins'),
      minFreeEnv: optInt(m, 'minFreeEnv'),
      dlDir: optStr(m, 'dlDir'),
      updates: optListOf(m, 'updates', UpdateChannel.fromJson),
      timeZone: optStr(m, 'timeZone'),
      webDir: optStr(m, 'webDir'),
      webBuild: optStr(m, 'webBuild'),
    );
  }

  final String version;

  /// Build date, if known.
  final String? build;
  final int startedAt;

  /// Hub time: uptime = time − startedAt.
  final int time;
  final DiskInfo disk;

  /// MINESYNC_ADDR as configured (e.g. `:8084`).
  final String http;
  final DnsStatus dns;
  final String dataDir;

  /// MINESYNC_HOSTS (besides literal IPs, localhost and the DNS zone).
  final List<String> allowedHosts;

  /// MINESYNC_ADMINS.
  final List<String> admins;

  /// MINESYNC_MIN_FREE in bytes: if set it wins over «Admin › History and disk».
  final int? minFreeEnv;

  /// MINESYNC_DL; null = no downloads.
  final String? dlDir;
  final List<UpdateChannel> updates;

  /// TZ.
  final String? timeZone;

  /// MINESYNC_WEB and id of the served build.
  final String? webDir;
  final String? webBuild;

  Map<String, Object?> toJson() => {
    'version': version,
    if (build != null) 'build': build,
    'startedAt': startedAt,
    'time': time,
    'disk': disk.toJson(),
    'http': http,
    'dns': dns.toJson(),
    'dataDir': dataDir,
    'allowedHosts': allowedHosts,
    'admins': admins,
    if (minFreeEnv != null) 'minFreeEnv': minFreeEnv,
    if (dlDir != null) 'dlDir': dlDir,
    if (updates.isNotEmpty) 'updates': [for (final u in updates) u.toJson()],
    if (timeZone != null) 'timeZone': timeZone,
    if (webDir != null) 'webDir': webDir,
    if (webBuild != null) 'webBuild': webBuild,
  };
}

// ---------------------------------------------------------------- disk and cleanup

/// Disk space used by a space, in bytes.
final class SpaceUsage {
  const SpaceUsage({
    required this.generations,
    required this.logical,
    required this.referenced,
    required this.exclusive,
    required this.computedAt,
    this.oldest,
  });

  factory SpaceUsage.fromJson(Object? j) {
    final m = obj(j, 'usage');
    return SpaceUsage(
      generations: integer(m, 'generations'),
      oldest: optInt(m, 'oldest'),
      logical: integer(m, 'logical'),
      referenced: integer(m, 'referenced'),
      exclusive: integer(m, 'exclusive'),
      computedAt: integer(m, 'computedAt'),
    );
  }

  /// Generations kept and the oldest one.
  final int generations;
  final int? oldest;

  /// Sum of the generation sizes as if there were no deduplication.
  final int logical;

  /// Distinct blobs used by at least one generation of the space.
  final int referenced;

  /// The part of [referenced] that no other space uses: how much is freed
  /// by deleting the space.
  final int exclusive;
  final int computedAt;

  Map<String, Object?> toJson() => {
    'generations': generations,
    if (oldest != null) 'oldest': oldest,
    'logical': logical,
    'referenced': referenced,
    'exclusive': exclusive,
    'computedAt': computedAt,
  };
}

/// `GET /usage`.
final class HubUsage {
  const HubUsage({
    required this.disk,
    required this.blobs,
    required this.dl,
    required this.spaces,
    required this.computedAt,
  });

  factory HubUsage.fromJson(Object? j) {
    final m = obj(j, 'usage');
    final sp = obj(m['spaces'], 'spaces');
    return HubUsage(
      disk: DiskInfo.fromJson(m['disk']),
      blobs: integer(m, 'blobs'),
      dl: integer(m, 'dl'),
      spaces: {for (final e in sp.entries) e.key: SpaceUsage.fromJson(e.value)},
      computedAt: integer(m, 'computedAt'),
    );
  }

  final DiskInfo disk;

  /// Bytes in blobs/ (everything the hub occupies for worlds).
  final int blobs;

  /// Bytes in MINESYNC_DL.
  final int dl;

  /// By space id.
  final Map<String, SpaceUsage> spaces;
  final int computedAt;

  Map<String, Object?> toJson() => {
    'disk': disk.toJson(),
    'blobs': blobs,
    'dl': dl,
    'spaces': {for (final e in spaces.entries) e.key: e.value.toJson()},
    'computedAt': computedAt,
  };
}

/// A row of the cleanup preview.
final class GcPreviewRow {
  const GcPreviewRow({
    required this.id,
    required this.name,
    required this.now,
    required this.after,
    required this.bytes,
    this.ownRules = false,
  });

  factory GcPreviewRow.fromJson(Object? j) {
    final m = obj(j, 'row');
    return GcPreviewRow(
      id: str(m, 'id'),
      name: str(m, 'name'),
      now: integer(m, 'now'),
      after: integer(m, 'after'),
      bytes: integer(m, 'bytes'),
      ownRules: optBool(m, 'ownRules') ?? false,
    );
  }

  final String id;
  final String name;

  /// Generations now and after the cleanup.
  final int now;
  final int after;

  /// Bytes that would be freed (blobs that no surviving generation, of any
  /// space, uses anymore).
  final int bytes;

  /// The space has its own history rules: the global preview uses them.
  final bool ownRules;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'now': now,
    'after': after,
    'bytes': bytes,
    if (ownRules) 'ownRules': true,
  };
}

/// Response of `POST /gc/preview` and `POST /spaces/{id}/gc/preview`.
final class GcPreview {
  const GcPreview({
    required this.spaces,
    required this.now,
    required this.after,
    required this.bytes,
    this.keep,
  });

  factory GcPreview.fromJson(Object? j) {
    final m = obj(j, 'preview');
    return GcPreview(
      keep: optInt(m, 'keep'),
      spaces: listOf(m, 'spaces', GcPreviewRow.fromJson),
      now: integer(m, 'now'),
      after: integer(m, 'after'),
      bytes: integer(m, 'bytes'),
    );
  }

  /// Manual cleanup «keep the last» N; null = retention rules.
  final int? keep;
  final List<GcPreviewRow> spaces;
  final int now;
  final int after;
  final int bytes;

  Map<String, Object?> toJson() => {
    if (keep != null) 'keep': keep,
    'spaces': [for (final r in spaces) r.toJson()],
    'now': now,
    'after': after,
    'bytes': bytes,
  };
}

/// Result of a cleanup (`POST /gc`, `POST /spaces/{id}/gc`).
final class GcReport {
  const GcReport({required this.generations, required this.blobs, required this.bytes});

  factory GcReport.fromJson(Object? j) {
    final m = obj(j, 'gc');
    return GcReport(
      generations: integer(m, 'generations'),
      blobs: integer(m, 'blobs'),
      bytes: integer(m, 'bytes'),
    );
  }

  final int generations;
  final int blobs;
  final int bytes;

  Map<String, Object?> toJson() => {'generations': generations, 'blobs': blobs, 'bytes': bytes};
}

/// Where the pattern excluding a path comes from.
enum ExclusionSource {
  system,
  profile,
  space,

  /// From the not yet saved list sent with the request.
  draft;

  static ExclusionSource parse(Object? v) => enumOf(values, v, 'pattern source');
}

/// Response of `POST /exclusions/test`.
final class ExclusionTest {
  const ExclusionTest({required this.path, required this.excluded, this.pattern, this.source});

  factory ExclusionTest.fromJson(Object? j) {
    final m = obj(j, 'test');
    return ExclusionTest(
      path: str(m, 'path'),
      excluded: boolean(m, 'excluded'),
      pattern: optStr(m, 'pattern'),
      source: m['source'] == null ? null : ExclusionSource.parse(m['source']),
    );
  }

  final String path;
  final bool excluded;

  /// The first pattern that excludes it (as written), if excluded.
  final String? pattern;
  final ExclusionSource? source;

  Map<String, Object?> toJson() => {
    'path': path,
    'excluded': excluded,
    if (pattern != null) 'pattern': pattern,
    if (source != null) 'source': source!.name,
  };
}
