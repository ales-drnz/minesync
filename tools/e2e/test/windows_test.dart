// Windows only: the installer run over an open MineSync, the launcher
// replacing itself, start at login with and without the taskbar, a window
// saved off screen, closing the window. CI only (see support.dart).
@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'support.dart';

void main() {
  late String v;
  late String v2;
  WindowsHost win() => host as WindowsHost;

  e2eGroup('windows', () {
    setUpAll(() {
      v = config!.version;
      v2 = laterVersion(v, 1);
    });

    check('the installer replaces a running installation', () async {
      await startAndWait(v);
      final setupLog = await win().runSetup();
      // the setup closes MineSync and writes state.json under its lock
      expect(setupLog, isNot(contains('state.lock busy')));
      await waitFor('MineSync closed by the setup', () async {
        return (await host.appPids()).isEmpty && (await host.launcherPids()).isEmpty;
      });
      expect((await host.state()).current, v);
      await startAndWait(v);
    });

    check('a promoted version brings a new launcher, swapped in place', () async {
      await host.stopAll();
      await host.cloneVersion(v, v2);
      final m = await Install.readVersionManifest(host.inst.versionDir(v2));
      final rel = m!['launcher']! as String;
      final next = File(p.joinAll([host.inst.versionDir(v2), ...rel.split('/')]));
      // trailing bytes change the hash, not what the executable does
      next.writeAsBytesSync(utf8.encode('\ne2e $v2\n'), mode: FileMode.append);
      await host.setPending(v2);
      await startAndWait(v2);
      await host.launcherLog.waitFor('launcher updated:');
      final self = File(win().launcherExe);
      expect(self.readAsBytesSync(), next.readAsBytesSync());
      expect(File('${self.path}.old').existsSync(), isTrue);

      // the next start runs the new launcher and removes the old one
      await host.stopAll();
      await startAndWait(v2);
      expect(File('${self.path}.old').existsSync(), isFalse);
      expect(host.launcherLog.sinceMark, isNot(contains('ERROR')));
    });

    check('started at login with a taskbar, the app waits in the tray', () async {
      if (!win().hasTaskbar) return markTestSkipped('this runner has no taskbar');
      await host.stopAll();
      final pid = await startAndWait(v2, args: ['--autostart']);
      await host.waitWindow(pid, (w) => !w.visible, 'window kept in the tray');
      expect(host.appLog.sinceMark, isNot(contains('tray unavailable')));
      await win().screenshot('autostart-tray');
    });

    check('started at login without a taskbar, the window is shown', () async {
      if (!win().hasTaskbar) return markTestSkipped('this runner has no taskbar');
      await host.stopAll();
      await win().stopExplorer();
      try {
        final pid = await startAndWait(v2, args: ['--autostart']);
        await host.appLog.waitFor('tray unavailable, falling back');
        await host.waitWindow(pid, (w) => w.visible, 'window shown without a tray');
      } finally {
        await win().startExplorer();
      }
    });

    check('a window saved off screen opens on a screen', () async {
      await host.stopAll();
      host.saveWindowBounds(-6000, -6000, 1100, 750);
      final pid = await startAndWait(v2);
      await host.waitWindow(pid, (w) => w.visible && w.fitsScreen(), 'window on a screen');
    });

    check('closing the window quits MineSync', () async {
      final pid = await host.waitApp();
      host.markLogs();
      await host.windows!.close(pid);
      await waitFor('MineSync closed', () async {
        return (await host.appPids()).isEmpty && (await host.launcherPids()).isEmpty;
      });
      expect(host.launcherLog.sinceMark, contains('$v2 exited: 0'));
    });
  });
}
