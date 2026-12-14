// The app's entry in the Linux menu and taskbar.
//
// On KDE and GNOME (especially with Wayland) the taskbar takes name and icon
// from the .desktop file installed with the same id as the window
// (APPLICATION_ID of the GTK runner). The AppImage contains it but the system
// does not see it: when started from the launcher or the AppImage, the entry
// and the icon are written to the user's folder, only if changed.
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

/// Id of the GTK window (linux/CMakeLists.txt, APPLICATION_ID).
const linuxAppId = 'io.github.alesdrnz.minesync_desktop';

/// Installs the entry and icon for the user. Does nothing outside Linux or
/// when the app does not start from the launcher or the AppImage (e.g.
/// `flutter run`), so the entry never points to a development executable.
Future<void> installLinuxDesktopEntry(Map<String, String> env, {void Function(String)? log}) async {
  if (!Platform.isLinux) return;
  final command = env['MINESYNC_LAUNCHER'] ?? env['APPIMAGE'];
  final home = env['HOME'];
  if (command == null || home == null) return;
  final data = env['XDG_DATA_HOME'] ?? '$home/.local/share';
  try {
    final icon = File('$data/icons/hicolor/256x256/apps/$linuxAppId.png');
    final png = (await rootBundle.load(
      'packages/ms_ui/assets/brand/minesync-256.png',
    )).buffer.asUint8List();
    if (!icon.existsSync() || !_same(icon.readAsBytesSync(), png)) {
      icon.parent.createSync(recursive: true);
      icon.writeAsBytesSync(png, flush: true);
    }
    final entry = File('$data/applications/$linuxAppId.desktop');
    final text = desktopEntry(command);
    if (!entry.existsSync() || entry.readAsStringSync() != text) {
      entry.parent.createSync(recursive: true);
      final tmp = File('${entry.path}.tmp')..writeAsStringSync(text, flush: true);
      tmp.renameSync(entry.path);
    }
  } on Object catch (e) {
    log?.call('menu entry not installed: $e');
  }
}

/// Content of the .desktop entry that starts [command].
String desktopEntry(String command) =>
    '''
[Desktop Entry]
Type=Application
Name=MineSync
GenericName=Minecraft world sync
GenericName[it]=Sincronizzazione dei mondi di Minecraft
Comment=Play on your Minecraft server with friends, one host at a time
Comment[it]=Giocate sul vostro server Minecraft tra amici, un host alla volta
Exec="${_escape(command)}"
Icon=$linuxAppId
Terminal=false
Categories=Game;
Keywords=minecraft;server;sync;world;
StartupWMClass=$linuxAppId
''';

/// Exec of .desktop entries: inside the quotes, " ` $ \ must be escaped.
String _escape(String s) => s.replaceAllMapped(RegExp(r'["`$\\]'), (m) => '\\${m[0]}');

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
