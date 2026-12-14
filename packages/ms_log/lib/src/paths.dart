// Dove stanno i log: una cartella per utente, la stessa per tutti i processi
// (app, launcher, guard) così il pacchetto di diagnostica li trova insieme.
import 'dart:io';

/// Cartella dei log per l'ambiente [env]; `MINESYNC_LOG_DIR` la sostituisce.
///
/// - Windows: `%LOCALAPPDATA%\MineSync\logs` (Local: non segue il profilo in
///   rete come Roaming)
/// - macOS: `~/Library/Logs/MineSync` (la mostra già Console.app)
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

/// Unisce [dir] e [name] con il separatore del sistema.
String joinPath(String dir, String name) {
  final sep = Platform.pathSeparator;
  return dir.endsWith(sep) || dir.endsWith('/') ? '$dir$name' : '$dir$sep$name';
}
