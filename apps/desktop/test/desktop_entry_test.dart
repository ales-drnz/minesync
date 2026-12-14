// Menu entry and icon on Linux: written for the user when the app starts
// from the launcher or the AppImage, never from a development start.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/platform/desktop_entry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the entry points to the launcher, with the window id and a quoted Exec', () {
    final text = desktopEntry(r'/home/alice/App "prova"/MineSync$.AppImage');
    expect(text, contains(r'Exec="/home/alice/App \"prova\"/MineSync\$.AppImage"'));
    expect(text, contains('Icon=$linuxAppId'));
    expect(text, contains('StartupWMClass=$linuxAppId'));
  });

  test('installs entry and icon in the user folder, only when needed', () async {
    if (!Platform.isLinux) return;
    final dir = Directory.systemTemp.createTempSync('ms_entry');
    addTearDown(() => dir.deleteSync(recursive: true));
    final env = {
      'HOME': dir.path,
      'XDG_DATA_HOME': '${dir.path}/data',
      'APPIMAGE': '/home/alice/MineSync.AppImage',
    };
    await installLinuxDesktopEntry(env, log: (s) => fail(s));
    final entry = File('${dir.path}/data/applications/$linuxAppId.desktop');
    final icon = File('${dir.path}/data/icons/hicolor/256x256/apps/$linuxAppId.png');
    expect(entry.readAsStringSync(), contains('Exec="/home/alice/MineSync.AppImage"'));
    expect(icon.lengthSync(), greaterThan(0));

    // without a launcher or AppImage (flutter run) nothing is written
    final dev = Directory.systemTemp.createTempSync('ms_entry_dev');
    addTearDown(() => dev.deleteSync(recursive: true));
    await installLinuxDesktopEntry({'HOME': dev.path});
    expect(Directory('${dev.path}/.local/share/applications').existsSync(), isFalse);
  });
}
