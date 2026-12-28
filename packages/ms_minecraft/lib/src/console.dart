// Reading the server console: from log lines to the facts that drive the
// session (startup done, players, save, shutdown).
//
// Basic rule: a fact is recognized ONLY as the body of a system log line,
// never from free text. Chat arrives on the same console and players control
// it: "<Bob> Saved the game", "/say", "/me", items renamed in death
// messages, chat mods that reformat names. A false "saved" would start the
// snapshot while the world is still being written, a false "left the game"
// would trigger the automatic shutdown with the server full.

/// Fact recognized in a console line.
sealed class ConsoleFact {
  const ConsoleFact();
}

/// Startup done ("Done (12.3s)! For help, type "help"").
final class ServerStarted extends ConsoleFact {
  const ServerStarted();

  @override
  bool operator ==(Object other) => other is ServerStarted;

  @override
  int get hashCode => (ServerStarted).hashCode;

  @override
  String toString() => 'ServerStarted()';
}

/// A player joined.
final class PlayerJoined extends ConsoleFact {
  const PlayerJoined(this.name);

  final String name;

  @override
  bool operator ==(Object other) => other is PlayerJoined && other.name == name;

  @override
  int get hashCode => Object.hash(PlayerJoined, name);

  @override
  String toString() => 'PlayerJoined($name)';
}

/// A player left.
final class PlayerLeft extends ConsoleFact {
  const PlayerLeft(this.name);

  final String name;

  @override
  bool operator ==(Object other) => other is PlayerLeft && other.name == name;

  @override
  int get hashCode => Object.hash(PlayerLeft, name);

  @override
  String toString() => 'PlayerLeft($name)';
}

/// The server confirms the world was written to disk ("Saved the game").
final class SaveConfirmed extends ConsoleFact {
  const SaveConfirmed();

  @override
  bool operator ==(Object other) => other is SaveConfirmed;

  @override
  int get hashCode => (SaveConfirmed).hashCode;

  @override
  String toString() => 'SaveConfirmed()';
}

/// Save in progress: on a big world lines keep arriving for minutes, and
/// they show the server is working rather than hung.
final class SavingStarted extends ConsoleFact {
  const SavingStarted();

  @override
  bool operator ==(Object other) => other is SavingStarted;

  @override
  int get hashCode => (SavingStarted).hashCode;

  @override
  String toString() => 'SavingStarted()';
}

/// Start of the shutdown.
final class ServerStopping extends ConsoleFact {
  const ServerStopping();

  @override
  bool operator ==(Object other) => other is ServerStopping;

  @override
  int get hashCode => (ServerStopping).hashCode;

  @override
  String toString() => 'ServerStopping()';
}

/// The server refuses to start because the EULA is not accepted: without
/// this fact the immediate exit would look like a crash.
final class EulaRequired extends ConsoleFact {
  const EulaRequired();

  @override
  bool operator ==(Object other) => other is EulaRequired;

  @override
  int get hashCode => (EulaRequired).hashCode;

  @override
  String toString() => 'EulaRequired()';
}

/// A decomposed log line: thread (null in the Paper format, which does not
/// print it), level and message body.
typedef _LogLine = ({String? thread, String level, String body});

// Log line formats in circulation:
//
//   [12:00:00] [Server thread/INFO]: body                                vanilla, Fabric
//   [Server thread/INFO]: body                                           no time
//   [12:00:00] [Server thread/INFO] [minecraft/MinecraftServer]: body    Forge
//   [29Jan2024 12:00:00.123] [Server thread/INFO] [net.minecraft…/]: body NeoForge
//   [12:00:00] [Server thread/INFO] (Minecraft) body                     Fabric/Quilt
//   [12:00:00 INFO]: body                                                Paper/Spigot
//
// The optional "> " in front is the jline console prompt.
final _threadFormat = RegExp(
  r'^(?:>\s*)*(?:\[[^\]\[]*\] )?\[([^\]\[/]+)/([A-Z]+)\]'
  r'(?: \[[A-Za-z0-9_.$/\-]*\]:| \([A-Za-z0-9_.$\- ]*\)|:) (.*)$',
);
final _paperFormat = RegExp(r'^(?:>\s*)*\[\d{1,2}:\d{2}:\d{2} ([A-Z]+)\]: (.*)$');

// ANSI sequences (Paper and jline colors): chat cannot contain the ESC
// character, so stripping them opens no way to forge anything.
final _ansi = RegExp('\x1B\\[[0-9;?]*[A-Za-z]');

const _serverThread = 'Server thread';

_LogLine? _split(String line) {
  var l = line;
  if (l.contains('\x1B')) l = l.replaceAll(_ansi, '');
  while (l.endsWith('\r') || l.endsWith('\n')) {
    l = l.substring(0, l.length - 1);
  }
  final m = _threadFormat.firstMatch(l);
  if (m != null) return (thread: m.group(1), level: m.group(2)!, body: m.group(3)!);
  final p = _paperFormat.firstMatch(l);
  if (p != null) return (thread: null, level: p.group(1)!, body: p.group(2)!);
  return null;
}

/// EXACT bodies with which the server confirms the save (vanilla,
/// Forge/NeoForge, Paper/Spigot, old Bukkit).
const _savedBodies = {
  'Saved the game',
  'Saved the game.',
  'All dimensions are saved',
  'ThreadedAnvilChunkStorage: All dimensions are saved',
  'Saved the world',
  'Saved the world.',
};

const _stoppingBodies = {'Stopping server', 'Stopping the server'};

// Player name: Java nick ([A-Za-z0-9_], up to 16) or Bedrock through
// Geyser/Floodgate, which prepends a dot. No spaces, brackets, asterisks or
// separators: those are exactly the characters /say, /me and chat mods use
// to build forged lines.
final _playerEvent = RegExp(r'^(\.?[A-Za-z0-9_]{1,16}) (joined|left) the game$');

final _done = RegExp(r'^Done \(\d+(?:[.,]\d+)?m?s\)!(?: |$)');

final _saving = RegExp(
  r'^(?:Saving chunks for level |Saving the game|Saving players$|Saving worlds$'
  r'|ThreadedAnvilChunkStorage(?: \([^)]*\))?: All chunks are saved$)',
);

/// Recognizes the fact contained in a console line, or null for chat and
/// everything else. Pure and stateless: the pending-flush rule (B-SESSION-15)
/// is applied by the session, which waits for the confirmation.
ConsoleFact? parseConsoleLine(String line) {
  final log = _split(line);
  if (log == null) return null;
  final body = log.body;
  final thread = log.thread;

  // EULA: in almost all versions the "main" thread prints it, before the
  // server thread exists. The body must still open the line.
  if ((log.level == 'INFO' || log.level == 'WARN') &&
      body.startsWith('You need to agree to the EULA in order to run the server')) {
    return const EulaRequired();
  }

  if (log.level != 'INFO') return null;
  if (thread != null && thread != _serverThread) return null;
  // Unsigned 1.19+ chat and classic chat: never system facts.
  if (body.startsWith('<') || body.startsWith('[Not Secure]')) return null;

  final trimmed = body.trimRight();
  if (_savedBodies.contains(trimmed)) return const SaveConfirmed();
  if (_stoppingBodies.contains(trimmed)) return const ServerStopping();
  if (_done.hasMatch(body)) return const ServerStarted();
  if (_saving.hasMatch(trimmed)) return const SavingStarted();
  final p = _playerEvent.firstMatch(trimmed);
  if (p != null) {
    final name = p.group(1)!;
    return p.group(2) == 'joined' ? PlayerJoined(name) : PlayerLeft(name);
  }
  return null;
}

/// Length beyond which a console line is truncated.
const int maxConsoleLine = 64 * 1024;

/// Suffix appended to truncated lines.
const String truncatedMarker = ' […]';

/// Truncates a line longer than [maxConsoleLine] units (B-SESSION-16).
/// Kilometer-long lines really are produced by ModLauncher classpath dumps
/// and by some mods that print a whole NBT.
String truncateConsoleLine(String line) {
  if (line.length <= maxConsoleLine) return line;
  var end = maxConsoleLine;
  // do not split a surrogate pair
  final last = line.codeUnitAt(end - 1);
  if (last >= 0xD800 && last <= 0xDBFF) end--;
  return line.substring(0, end) + truncatedMarker;
}
