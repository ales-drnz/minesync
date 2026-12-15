// World data read by the hub from the HEAD blobs (level.dat,
// server.properties, mods/, world/stats, ops.json, whitelist.json,
// usercache.json) and session statistics. All cached per generation; no
// data from external services (no Mojang skins).
import 'json.dart';
import 'models.dart';

/// World difficulty.
enum Difficulty {
  peaceful,
  easy,
  normal,
  hard;

  static Difficulty parse(Object? v) => enumOf(values, v, 'difficulty');
}

/// Game mode.
enum GameMode {
  survival,
  creative,
  adventure,
  spectator;

  static GameMode parse(Object? v) => enumOf(values, v, 'mode');
}

/// Coordinates of a block.
final class BlockPos {
  const BlockPos(this.x, this.y, this.z);

  factory BlockPos.fromJson(Object? j) {
    final m = obj(j, 'pos');
    return BlockPos(integer(m, 'x'), integer(m, 'y'), integer(m, 'z'));
  }

  final int x;
  final int y;
  final int z;

  Map<String, Object?> toJson() => {'x': x, 'y': y, 'z': z};
}

/// From `level.dat` (B-META-01). Every field is null if the file lacks it.
final class LevelInfo {
  const LevelInfo({
    this.name,
    this.version,
    this.dataVersion,
    this.difficulty,
    this.hardcore,
    this.gameMode,
    this.day,
    this.timeTicks,
    this.spawn,
    this.seed,
  });

  factory LevelInfo.fromJson(Object? j) {
    final m = obj(j, 'level');
    return LevelInfo(
      name: optStr(m, 'name'),
      version: optStr(m, 'version'),
      dataVersion: optInt(m, 'dataVersion'),
      difficulty: m['difficulty'] == null ? null : Difficulty.parse(m['difficulty']),
      hardcore: optBool(m, 'hardcore'),
      gameMode: m['gameMode'] == null ? null : GameMode.parse(m['gameMode']),
      day: optInt(m, 'day'),
      timeTicks: optInt(m, 'timeTicks'),
      spawn: m['spawn'] == null ? null : BlockPos.fromJson(m['spawn']),
      seed: optStr(m, 'seed'),
    );
  }

  /// `LevelName`.
  final String? name;

  /// `Version.Name`, es. `1.21.1`.
  final String? version;
  final int? dataVersion;
  final Difficulty? difficulty;
  final bool? hardcore;
  final GameMode? gameMode;

  /// In-game day: `Time / 24000`.
  final int? day;

  /// Age of the world in ticks (`Time`; 20 ticks = 1 s).
  final int? timeTicks;
  final BlockPos? spawn;

  /// 64-bit seed as a decimal string: it does not fit in a JS number.
  final String? seed;

  Map<String, Object?> toJson() => {
    if (name != null) 'name': name,
    if (version != null) 'version': version,
    if (dataVersion != null) 'dataVersion': dataVersion,
    if (difficulty != null) 'difficulty': difficulty!.name,
    if (hardcore != null) 'hardcore': hardcore,
    if (gameMode != null) 'gameMode': gameMode!.name,
    if (day != null) 'day': day,
    if (timeTicks != null) 'timeTicks': timeTicks,
    if (spawn != null) 'spawn': spawn!.toJson(),
    if (seed != null) 'seed': seed,
  };
}

/// From `server.properties` (read only). Fields null if missing.
final class ServerProperties {
  const ServerProperties({
    this.motd,
    this.maxPlayers,
    this.pvp,
    this.whitelist,
    this.whitelistCount,
    this.viewDistance,
    this.simulationDistance,
    this.port,
    this.onlineMode,
  });

  factory ServerProperties.fromJson(Object? j) {
    final m = obj(j, 'properties');
    return ServerProperties(
      motd: optStr(m, 'motd'),
      maxPlayers: optInt(m, 'maxPlayers'),
      pvp: optBool(m, 'pvp'),
      whitelist: optBool(m, 'whitelist'),
      whitelistCount: optInt(m, 'whitelistCount'),
      viewDistance: optInt(m, 'viewDistance'),
      simulationDistance: optInt(m, 'simulationDistance'),
      port: optInt(m, 'port'),
      onlineMode: optBool(m, 'onlineMode'),
    );
  }

  /// Plain text: the `§x` formatting codes are stripped by the hub.
  final String? motd;
  final int? maxPlayers;
  final bool? pvp;

  /// `white-list`.
  final bool? whitelist;

  /// Entries of `whitelist.json`.
  final int? whitelistCount;
  final int? viewDistance;
  final int? simulationDistance;

  /// `server-port`.
  final int? port;
  final bool? onlineMode;

  Map<String, Object?> toJson() => {
    if (motd != null) 'motd': motd,
    if (maxPlayers != null) 'maxPlayers': maxPlayers,
    if (pvp != null) 'pvp': pvp,
    if (whitelist != null) 'whitelist': whitelist,
    if (whitelistCount != null) 'whitelistCount': whitelistCount,
    if (viewDistance != null) 'viewDistance': viewDistance,
    if (simulationDistance != null) 'simulationDistance': simulationDistance,
    if (port != null) 'port': port,
    if (onlineMode != null) 'onlineMode': onlineMode,
  };
}

/// `GET /spaces/{id}/world`.
final class WorldInfo {
  const WorldInfo({
    required this.n,
    required this.chip,
    this.level,
    this.properties,
    this.modsBytes = 0,
    this.players = 0,
    this.icon = false,
  });

  factory WorldInfo.fromJson(Object? j) {
    final m = obj(j, 'world');
    return WorldInfo(
      n: integer(m, 'n'),
      chip: WorldChip.fromJson(m['chip']),
      level: m['level'] == null ? null : LevelInfo.fromJson(m['level']),
      properties: m['properties'] == null ? null : ServerProperties.fromJson(m['properties']),
      modsBytes: optInt(m, 'modsBytes') ?? 0,
      players: optInt(m, 'players') ?? 0,
      icon: optBool(m, 'icon') ?? false,
    );
  }

  /// Generation the data was read from (the HEAD).
  final int n;
  final WorldChip chip;

  /// null without a readable `level.dat`.
  final LevelInfo? level;
  final ServerProperties? properties;
  final int modsBytes;

  /// Known players (see `GET /spaces/{id}/players`).
  final int players;

  /// `server-icon.png` is present (`GET /spaces/{id}/icon`).
  final bool icon;

  Map<String, Object?> toJson() => {
    'n': n,
    'chip': chip.toJson(),
    if (level != null) 'level': level!.toJson(),
    if (properties != null) 'properties': properties!.toJson(),
    'modsBytes': modsBytes,
    'players': players,
    'icon': icon,
  };
}

/// A jar in `mods/` (B-META-02, B-META-03).
final class ModInfo {
  const ModInfo({
    required this.file,
    required this.size,
    required this.h,
    this.id,
    this.name,
    this.version,
    this.loader,
    this.mcVersion,
    this.authors = const [],
    this.description,
    this.homepage,
    this.license,
    this.icon = false,
    this.since,
    this.updated,
    this.changed = false,
  });

  factory ModInfo.fromJson(Object? j) {
    final m = obj(j, 'mod');
    return ModInfo(
      file: str(m, 'file'),
      size: integer(m, 'size'),
      h: str(m, 'h'),
      id: optStr(m, 'id'),
      name: optStr(m, 'name'),
      version: optStr(m, 'version'),
      loader: m['loader'] == null ? null : Loader.parse(m['loader']),
      mcVersion: optStr(m, 'mcVersion'),
      authors: strings(m, 'authors'),
      description: optStr(m, 'description'),
      homepage: optStr(m, 'homepage'),
      license: optStr(m, 'license'),
      icon: optBool(m, 'icon') ?? false,
      since: optInt(m, 'since'),
      updated: optInt(m, 'updated'),
      changed: optBool(m, 'changed') ?? false,
    );
  }

  /// File name in `mods/` (it is also the id in the icon URL).
  final String file;
  final int size;

  /// SHA-256 of the jar.
  final String h;
  final String? id;
  final String? name;
  final String? version;
  final Loader? loader;

  /// Minecraft version declared in the dependencies.
  final String? mcVersion;
  final List<String> authors;
  final String? description;

  /// Only `http`/`https` URLs (B-META-05); anything else becomes null.
  final String? homepage;
  final String? license;

  /// The jar has a PNG icon (`GET /spaces/{id}/mods/{file}/icon`).
  final bool icon;

  /// Oldest generation (among the kept ones) from which the file is present
  /// without interruption, and the last one in which the content changed.
  /// null if the hub did not compute it.
  final int? since;
  final int? updated;

  /// Added or changed in the HEAD compared to the previous one.
  final bool changed;

  /// The jar declares no metadata.
  bool get bare => name == null && version == null && authors.isEmpty;

  Map<String, Object?> toJson() => {
    'file': file,
    'size': size,
    'h': h,
    if (id != null) 'id': id,
    if (name != null) 'name': name,
    if (version != null) 'version': version,
    if (loader != null) 'loader': loader!.name,
    if (mcVersion != null) 'mcVersion': mcVersion,
    if (authors.isNotEmpty) 'authors': authors,
    if (description != null) 'description': description,
    if (homepage != null) 'homepage': homepage,
    if (license != null) 'license': license,
    'icon': icon,
    if (since != null) 'since': since,
    if (updated != null) 'updated': updated,
    if (changed) 'changed': true,
  };
}

/// `GET /spaces/{id}/mods`.
final class ModList {
  const ModList({required this.n, required this.chip, required this.bytes, required this.mods});

  factory ModList.fromJson(Object? j) {
    final m = obj(j, 'mods');
    return ModList(
      n: integer(m, 'n'),
      chip: WorldChip.fromJson(m['chip']),
      bytes: integer(m, 'bytes'),
      mods: listOf(m, 'mods', ModInfo.fromJson),
    );
  }

  final int n;
  final WorldChip chip;

  /// Sum of the jar sizes.
  final int bytes;

  /// Sorted by name (or file if nameless), case-insensitive.
  final List<ModInfo> mods;

  Map<String, Object?> toJson() => {
    'n': n,
    'chip': chip.toJson(),
    'bytes': bytes,
    'mods': [for (final x in mods) x.toJson()],
  };
}

/// A player of the world.
final class PlayerInfo {
  const PlayerInfo({
    required this.uuid,
    this.name,
    this.op = false,
    this.opLevel,
    this.whitelisted = false,
    this.online = false,
    this.lastSeen,
    this.playTicks = 0,
    this.deaths = 0,
    this.mobKills = 0,
    this.distanceCm = 0,
  });

  factory PlayerInfo.fromJson(Object? j) {
    final m = obj(j, 'player');
    return PlayerInfo(
      uuid: str(m, 'uuid'),
      name: optStr(m, 'name'),
      op: optBool(m, 'op') ?? false,
      opLevel: optInt(m, 'opLevel'),
      whitelisted: optBool(m, 'whitelisted') ?? false,
      online: optBool(m, 'online') ?? false,
      lastSeen: optInt(m, 'lastSeen'),
      playTicks: optInt(m, 'playTicks') ?? 0,
      deaths: optInt(m, 'deaths') ?? 0,
      mobKills: optInt(m, 'mobKills') ?? 0,
      distanceCm: optInt(m, 'distanceCm') ?? 0,
    );
  }

  /// UUID with dashes, lowercase: the client derives the avatar from it.
  final String uuid;

  /// From usercache.json, ops.json or whitelist.json; null if none has it.
  final String? name;
  final bool op;
  final int? opLevel;
  final bool whitelisted;

  /// In the `players` list of the live lock (compared by name).
  final bool online;

  /// Estimate of the last login: `expiresOn` of usercache.json minus a month.
  final int? lastSeen;

  /// `minecraft:custom` / `minecraft:play_time` (20 ticks = 1 s).
  final int playTicks;
  final int deaths;
  final int mobKills;

  /// Sum of the `*_one_cm` on-foot movement stats (walk, sprint, crouch,
  /// swim, walk_on_water, walk_under_water), in centimeters.
  final int distanceCm;

  Map<String, Object?> toJson() => {
    'uuid': uuid,
    if (name != null) 'name': name,
    'op': op,
    if (opLevel != null) 'opLevel': opLevel,
    'whitelisted': whitelisted,
    'online': online,
    if (lastSeen != null) 'lastSeen': lastSeen,
    'playTicks': playTicks,
    'deaths': deaths,
    'mobKills': mobKills,
    'distanceCm': distanceCm,
  };
}

/// `GET /spaces/{id}/players`.
final class PlayerList {
  const PlayerList({required this.n, required this.ts, required this.players});

  factory PlayerList.fromJson(Object? j) {
    final m = obj(j, 'players');
    return PlayerList(
      n: integer(m, 'n'),
      ts: integer(m, 'ts'),
      players: listOf(m, 'players', PlayerInfo.fromJson),
    );
  }

  /// Generation read and its date.
  final int n;
  final int ts;
  final List<PlayerInfo> players;

  Map<String, Object?> toJson() => {
    'n': n,
    'ts': ts,
    'players': [for (final p in players) p.toJson()],
  };
}

/// A leaderboard entry: hours played (Minecraft players) or hosted
/// (members).
final class RankEntry {
  const RankEntry({required this.name, required this.ms, this.memberId});

  factory RankEntry.fromJson(Object? j) {
    final m = obj(j, 'rank');
    return RankEntry(name: str(m, 'name'), ms: integer(m, 'ms'), memberId: optStr(m, 'memberId'));
  }

  final String name;
  final int ms;

  /// Only for hosting.
  final String? memberId;

  Map<String, Object?> toJson() => {
    'name': name,
    'ms': ms,
    if (memberId != null) 'memberId': memberId,
  };
}

/// `GET /spaces/{id}/stats`: from the kept sessions («Admin › Statistics»),
/// not since the beginning of the world.
final class SpaceStats {
  const SpaceStats({
    required this.kept,
    required this.sessions,
    this.play = const [],
    this.hosting = const [],
  });

  factory SpaceStats.fromJson(Object? j) {
    final m = obj(j, 'stats');
    return SpaceStats(
      kept: integer(m, 'kept'),
      sessions: listOf(m, 'sessions', SessionRecord.fromJson),
      play: optListOf(m, 'play', RankEntry.fromJson),
      hosting: optListOf(m, 'hosting', RankEntry.fromJson),
    );
  }

  /// How many sessions are kept at most.
  final int kept;

  /// From the most recent; the one in progress, if any, is first.
  final List<SessionRecord> sessions;

  /// Leaderboards, from the highest.
  final List<RankEntry> play;
  final List<RankEntry> hosting;

  Map<String, Object?> toJson() => {
    'kept': kept,
    'sessions': [for (final s in sessions) s.toJson()],
    'play': [for (final r in play) r.toJson()],
    'hosting': [for (final r in hosting) r.toJson()],
  };
}
