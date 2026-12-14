// App configuration on this PC: hub, servers linked to folders and local
// preferences. A JSON file in the operating system's configuration folder,
// written atomically.
import 'dart:convert';
import 'dart:io';

import 'atomic.dart';

/// MineSync configuration folder for this user.
String configDir(Map<String, String> env) {
  final override = env['MINESYNC_CONFIG_DIR'];
  if (override != null && override.isNotEmpty) return override;
  if (Platform.isWindows) {
    return '${env['APPDATA'] ?? '${env['USERPROFILE']}\\AppData\\Roaming'}\\MineSync';
  }
  final home = env['HOME'] ?? '.';
  if (Platform.isMacOS) return '$home/Library/Application Support/MineSync';
  final xdg = env['XDG_CONFIG_HOME'];
  return '${xdg != null && xdg.isNotEmpty ? xdg : '$home/.config'}/minesync';
}

final class AppConfig {
  AppConfig({this.hub, Map<String, String>? links, this.lang, Map<String, Object?>? prefs})
    : links = links ?? <String, String>{},
      prefs = prefs ?? <String, Object?>{};

  /// Reads the configuration; a missing file gives an empty configuration,
  /// an unreadable one is an error (better to stop than to forget the links).
  static AppConfig load(String dir) {
    final f = File('$dir${Platform.pathSeparator}config.json');
    if (!f.existsSync()) return AppConfig();
    final j = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    final links = (j['links'] as Map<String, Object?>?) ?? const {};
    return AppConfig(
      hub: j['hub'] as String?,
      links: {for (final e in links.entries) e.key: e.value! as String},
      lang: j['lang'] as String?,
      prefs: (j['prefs'] as Map<String, Object?>?) ?? {},
    );
  }

  String? hub;

  /// Server (space id) → absolute local folder.
  final Map<String, String> links;
  String? lang;

  /// Local app preferences (theme, bandwidth, per server…): JSON values.
  final Map<String, Object?> prefs;

  Future<void> save(String dir) async {
    Directory(dir).createSync(recursive: true);
    await writeAtomic(
      '$dir${Platform.pathSeparator}config.json',
      utf8.encode(
        const JsonEncoder.withIndent('  ').convert({
          'v': 1,
          'hub': ?hub,
          'links': links,
          'lang': ?lang,
          if (prefs.isNotEmpty) 'prefs': prefs,
        }),
      ),
    );
  }
}
