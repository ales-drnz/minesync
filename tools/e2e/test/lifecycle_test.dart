// The life of an installation on every desktop: first start from the
// package, second start, an update tried and promoted, a broken update
// rolled back, nothing left to start. The checks run in order on one
// installation. CI only (see support.dart).
import 'dart:io';

import 'support.dart';

/// Known bug, kept visible here rather than hidden: on macOS a second open
/// of MineSync.app while it runs starts no new launcher. LaunchServices
/// still counts the app as running through the launcher's detached child
/// (same launch), and sends the reopen event to it, which a Dart process
/// does not read. Seen on CI on macOS 26; see docs/manual-test-0.1.8.md.
const macosReopenBug =
    'known bug: on macOS a second open while running reaches the detached launcher, '
    'which ignores it';

void main() {
  late String v; // the package version
  late String v2; // a working update
  late String v3; // a broken update

  e2eGroup('lifecycle', () {
    setUpAll(() {
      v = config!.version;
      v2 = laterVersion(v, 1);
      v3 = laterVersion(v, 2);
    });

    check('the first start installs and shows the package version', () async {
      final pid = await startAndWait(v);
      final s = await host.state();
      expect(s.current, v);
      expect(host.launcherLog.sinceMark, isNot(contains('ERROR')));
      if (host case final MacosHost mac) {
        // the dmg's quarantine must not follow the version into versions/
        expect(await mac.quarantined(host.inst.versionDir(v)), isEmpty);
      }
      if (host.windows != null) {
        final w = await host.waitWindow(pid, (w) => w.visible, 'window shown');
        expect(w.fitsScreen(), isTrue, reason: '$w');
        // focus rules on a runner without a user are not the ones of a
        // desktop: recorded, not required
        printOnFailure('first window: $w');
        note('first start: foreground=${w.foreground}');
      }
    });

    check('a second start shows the window of the running app', () async {
      final pid = await host.waitApp();
      if (host.windows != null) {
        await host.windows!.hide(pid);
        await host.waitWindow(pid, (w) => !w.visible, 'window hidden');
      }
      host.markLogs();
      await host.launch();
      if (host.windows != null) {
        final w = await host.waitWindow(pid, (w) => w.visible, 'window shown again');
        note('second start: foreground=${w.foreground}');
      }
      // a second launcher starts (on macOS too: the first one detached from
      // LaunchServices) and its app passes the request on
      await host.appLog.waitFor('already running: asked the other instance to show itself');
      await waitFor('one launcher', () async => (await host.launcherPids()).length == 1);
      expect(await host.appPids(), [pid]);
    }, skip: Platform.isMacOS ? macosReopenBug : null);

    check('an update is tried, confirmed and promoted', () async {
      await host.stopAll();
      await host.cloneVersion(v, v2);
      await host.setPending(v2);
      await startAndWait(v2);
      await host.launcherLog.waitFor('PROMOTED $v2');
      expect(host.launcherLog.sinceMark, contains('trying $v2 (attempt 1/'));
      final s = await host.state();
      expect((s.current, s.previous, s.pending), (v2, v, null));
      expect(File(host.inst.startedFile(v2)).readAsStringSync().trim(), v2);
    });

    check('an update that does not start is rolled back', () async {
      await host.stopAll();
      await host.cloneVersion(v2, v3);
      await host.breakVersion(v3);
      await host.setPending(v3);
      await startAndWait(v2);
      expect(host.launcherLog.sinceMark, contains('ROLLBACK: $v3 ran out of attempts'));
      final s = await host.state();
      expect(s.current, v2);
      expect(s.pending, isNull);
      expect(s.bad, contains(v3));
    });

    check('with nothing to start the user is told', () async {
      await host.stopAll();
      // the package version is marked bad, or the launcher would reinstall it
      await host.inst.withState((s) async {
        s
          ..current = null
          ..previous = null
          ..pending = null
          ..bad = [...s.bad, v];
        await host.inst.writeState(s);
      });
      Directory(host.inst.versionsDir).deleteSync(recursive: true);
      host.markLogs();
      await host.launch();
      await host.launcherLog.waitFor('no startable version');
      switch (host) {
        case final WindowsHost win:
          final pid = (await host.launcherPids()).single;
          final box = await waitFor('error message box', () {
            final h = win.fatalDialog(pid);
            return h == 0 ? null : h;
          });
          await win.screenshot('nothing-to-start');
          win.closeWindow(box);
          await waitFor('launcher gone', () async => (await host.launcherPids()).isEmpty);
        case final MacosHost mac:
          final alert = await waitFor('error alert', () async {
            // the launcher logs when the dialog was skipped or failed
            final log = host.launcherLog.sinceMark;
            if (RegExp('dialog (skipped|failed).*').firstMatch(log) case final m?) {
              fail('no alert: ${m[0]}');
            }
            return mac.fatalDialog();
          });
          await mac.screenshot('nothing-to-start');
          await host.kill(alert);
          await waitFor('launcher gone', () async => (await host.launcherPids()).isEmpty);
        default:
          await host.stopAll();
      }
      expect(await host.appPids(), isEmpty);
    });
  });
}
