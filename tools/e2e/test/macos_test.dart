// macOS only: reopening from the Dock, start at login in the menu bar,
// Cmd+Q, a window saved off screen. CI only (see support.dart).
@TestOn('mac-os')
library;

import 'support.dart';

void main() {
  late String v;
  MacosHost mac() => host as MacosHost;

  e2eGroup('macos', () {
    setUpAll(() => v = config!.version);

    check('reopening from the Dock shows the hidden window', () async {
      final pid = await startAndWait(v);
      await host.windows!.hide(pid);
      await host.waitWindow(pid, (w) => !w.visible, 'window hidden');
      await mac().reopen();
      await host.waitWindow(pid, (w) => w.visible, 'window shown again');
    });

    check('started at login, the app waits in the menu bar', () async {
      await host.stopAll();
      final pid = await startAndWait(v, args: ['--autostart']);
      await host.waitWindow(pid, (w) => !w.visible, 'window kept in the menu bar');
      expect(host.appLog.sinceMark, isNot(contains('tray unavailable')));
      // the icon itself is judged by eye
      await mac().screenshot('menu-bar');
    });

    check('a window saved off screen opens on a screen', () async {
      await host.stopAll();
      host.saveWindowBounds(-6000, -6000, 1100, 750);
      final pid = await startAndWait(v);
      await host.waitWindow(pid, (w) => w.visible && w.fitsScreen(), 'window on a screen');
    });

    check('Cmd+Q quits MineSync', () async {
      final pid = await host.waitApp();
      host.markLogs();
      await mac().quit(pid);
      await waitFor('MineSync closed', () async {
        return (await host.appPids()).isEmpty &&
            (await host.launcherPids()).isEmpty &&
            (await mac().stubPids()).isEmpty;
      });
      expect(host.launcherLog.sinceMark, contains('$v exited: 0'));
    });
  });
}
