// Where logs live: one folder per user, the same for all processes (app,
// launcher, guard) so the diagnostics bundle finds them together.
import 'dart:io';

/// Log folder for the environment [env]; `MINESYNC_LOG_DIR` overrides it.
///
/// - Windows: `%LOCALAPPDATA%\MineSync\logs` (Local: it does not follow the
///   network profile like Roaming does)
/// - macOS: `~/Library/Logs/MineSync` (Console.app already shows it)
/// - Linux: `${XDG_STATE_HOME:-~/.local/state}/minesync/logs`
String logDir(Map<String, String> env, {String? os}) {
  final override = env['MINESYNC_LOG_DIR'];
  if (override != null && override.isNotEmpty) return override;
  final sys = os ?? Platform.operatingSystem;
  if (sys == 'windows') {
    final local = env['LOCALAPPDATA'];
    final base = local != null && local.isNotEmpty
        ? local
        : '${env['USERPROFILE'] ?? '.'}\\AppData\\Local';
    return '$base\\MineSync\\logs';
  }
  final home = env['HOME'] ?? '.';
  if (sys == 'macos') return '$home/Library/Logs/MineSync';
  final xdg = env['XDG_STATE_HOME'];
  return '${xdg != null && xdg.isNotEmpty ? xdg : '$home/.local/state'}/minesync/logs';
}

/// Joins [dir] and [name] with the system separator.
String joinPath(String dir, String name) {
  final sep = Platform.pathSeparator;
  return dir.endsWith(sep) || dir.endsWith('/') ? '$dir$name' : '$dir$sep$name';
}
