// Platform services without plugins (as in tests or on a system missing a
// library): the app must still start with the inert services. Plus the pure
// parts: saved window size, tray menu.
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/l10n/l10n.dart';
import 'package:minesync_desktop/src/platform/desktop_platform.dart';
import 'package:minesync_desktop/src/platform/desktop_tray.dart';
import 'package:minesync_desktop/src/platform/desktop_window.dart';
import 'package:minesync_desktop/src/platform/platform.dart';
import 'package:minesync_desktop/src/platform/tray_status.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:minesync_desktop/src/update/update_service.dart';

import '../support/app_harness.dart';

final class _RecordingTray implements TrayService {
  String? tooltip;
  List<TrayAction> actions = const [];
  var disposed = false;
  @override
  Future<void> setStatus({required String tooltip, required List<TrayAction> actions}) async {
    this.tooltip = tooltip;
    this.actions = actions;
  }

  @override
  Future<void> dispose() async => disposed = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('missing plugins: everything falls back to the inert ones without errors', () async {
    final logs = <String>[];
    final d = await DesktopPlatform.create(env: const {}, log: logs.add);
    expect(d.window, isNull);
    expect(d.tray, isNull);
    // local_notifier on Linux and macOS does not talk to the native side until
    // it shows a notification: there the fallback happens inside show().
    expect(d.unavailable, containsAll(['window', 'tray']));
    expect(logs, hasLength(d.unavailable.length));
    // the inert services answer anyway
    await d.services.window.minimize();
    await d.services.notifications.show(title: 't', body: 'b');
    expect(d.services.updates, isA<HubUpdateService>());
    expect((d.services.updates as HubUpdateService).managed, isFalse);
    final state = testState();
    await d.attach(state);
    await d.dispose();
  });

  test('plugins that fail halfway: same fallback', () async {
    final d = await DesktopPlatform.create(
      env: const {},
      log: (_) {},
      window: () async => throw StateError('niente finestra'),
      tray: (_) async => throw StateError('niente barra di sistema'),
      notifications: () async => throw StateError('niente libnotify'),
    );
    expect(d.unavailable, ['window', 'tray', 'notifications']);
  });

  test('the real constructors launch without plugins (they do not hang)', () async {
    await expectLater(DesktopWindow.create(), throwsA(anything));
    await expectLater(DesktopTray.create(onOpen: () {}), throwsA(anything));
  });

  test('icon linked to the state: menu updated, "quit" and "open"', () async {
    final tray = _RecordingTray();
    final d = await DesktopPlatform.create(
      env: const {'MINESYNC_AUTOSTART': '1'},
      log: (_) {},
      tray: (_) async => tray,
    );
    expect(d.autostarted, isTrue);
    final state = testState()..config.hub = 'http://hub.test:8084';
    await d.attach(state);
    state.debugSet(connection: Connection.online);
    expect(tray.tooltip, contains('MineSync'));
    expect(tray.actions.map((a) => a.label), contains('Apri MineSync'));
    await d.dispose();
    expect(tray.disposed, isTrue);
  });

  group('saved sizes', () {
    const screen = Rect.fromLTWH(0, 0, 1920, 1080);

    test('valid rectangle on a screen: restored', () {
      final r = restorableBounds({'x': 100, 'y': 50, 'w': 1300, 'h': 900}, [screen]);
      expect(r, const Rect.fromLTWH(100, 50, 1300, 900));
    });

    test('never below the minimum size', () {
      final r = restorableBounds({'x': 0, 'y': 0, 'w': 300, 'h': 200}, [screen]);
      expect(r!.size, minWindowSize);
    });

    test('on a disconnected or unreadable monitor: start again from the center', () {
      expect(restorableBounds({'x': 4000, 'y': 50, 'w': 1300, 'h': 900}, [screen]), isNull);
      expect(restorableBounds({'x': 'a'}, [screen]), isNull);
      expect(restorableBounds(null, [screen]), isNull);
    });

    test('saved on a larger monitor: fitted into the screen', () {
      const laptop = Rect.fromLTWH(0, 0, 1366, 728);
      final r = restorableBounds({'x': 200, 'y': 100, 'w': 2400, 'h': 1300}, [laptop]);
      expect(r, laptop);
    });

    test('partly past the right edge: moved back in, size kept', () {
      final r = restorableBounds({'x': 1500, 'y': 50, 'w': 1100, 'h': 700}, [screen]);
      expect(r, Rect.fromLTWH(screen.right - 1100, 50, 1100, 700));
    });

    test('across two screens: fitted into the one with most of the title bar', () {
      const left = Rect.fromLTWH(0, 0, 1920, 1080);
      const right = Rect.fromLTWH(1920, 0, 2560, 1440);
      final r = restorableBounds({'x': 1500, 'y': 100, 'w': 1300, 'h': 900}, [left, right]);
      expect(r, const Rect.fromLTWH(1920, 100, 1300, 900));
      // a monitor left of the primary has negative coordinates
      const west = Rect.fromLTWH(-1920, 0, 1920, 1080);
      final w = restorableBounds({'x': -1800, 'y': 30, 'w': 1300, 'h': 900}, [left, west]);
      expect(w, const Rect.fromLTWH(-1800, 30, 1300, 900));
    });

    test('first start: default size, centered on the primary screen', () {
      expect(
        firstStartBounds([screen]),
        Rect.fromCenter(center: screen.center, width: 1280, height: 800),
      );
      // the primary is the one at the origin, wherever it is in the list
      const west = Rect.fromLTWH(-1920, 0, 1920, 1080);
      expect(firstStartBounds([west, screen])!.center, screen.center);
      expect(firstStartBounds(const []), isNull);
    });

    test('first start on a small screen: shrunk to fit it', () {
      // 1366×768 laptop without the taskbar, and a 1024×768 VM
      const laptop = Rect.fromLTWH(0, 0, 1366, 728);
      expect(firstStartBounds([laptop]), const Rect.fromLTWH(43, 0, 1280, 728));
      const vm = Rect.fromLTWH(0, 0, 1024, 720);
      expect(firstStartBounds([vm]), vm);
    });

    test('unknown screens: trust the saved one', () {
      expect(restorableBounds({'x': 4000, 'y': 0, 'w': 1300, 'h': 900}, const []), isNotNull);
    });

    test('saved preference: integers and maximized state', () {
      expect(boundsPref(const Rect.fromLTWH(1.4, 2.6, 1300, 900), maximized: true), {
        'x': 1,
        'y': 3,
        'w': 1300,
        'h': 900,
        'max': true,
      });
    });
  });

  group('tray menu', () {
    test('without hub: only open and quit', () {
      final state = testState();
      final (tooltip, actions) = trayContent(state, onOpen: () {}, onQuit: () {});
      expect(tooltip, 'MineSync');
      expect(actions.map((a) => a.label), ['Apri MineSync', '', 'Esci']);
    });

    test('with hub: hub and server status, read-only', () {
      var quit = 0;
      final state = testState()..config.hub = 'http://hub.test:8084';
      final (tooltip, actions) = trayContent(state, onOpen: () {}, onQuit: () => quit++);
      expect(tooltip, startsWith('MineSync: '));
      final servers = actions.where((a) => !a.enabled).map((a) => a.label).toList();
      expect(servers.length, 1 + state.spaces.length);
      expect(servers.skip(1).every((l) => l.contains(': ')), isTrue);
      actions.last.onSelected();
      expect(quit, 1);
    });

    test('hub offline: no servers', () {
      final state = testState()
        ..config.hub = 'http://hub.test:8084'
        ..debugSet(connection: Connection.offline);
      final (_, actions) = trayContent(state, onOpen: () {}, onQuit: () {});
      expect(actions.where((a) => !a.enabled), hasLength(1));
    });

    test('in English', () async {
      final state = testState();
      await state.setLang(Lang.en);
      final (_, actions) = trayContent(state, onOpen: () {}, onQuit: () {});
      expect(actions.first.label, 'Open MineSync');
      expect(actions.last.label, 'Quit');
    });
  });

  group('minimum size of the window', () {
    const wanted = Size(2048, 1400);
    const small = Rect.fromLTWH(0, 0, 1366, 728);
    const large = Rect.fromLTWH(1366, 0, 2560, 1400);

    test('a screen large enough: unchanged', () {
      expect(reachableMinimum(wanted, large.deflate(20), [large]), wanted);
      expect(reachableMinimum(minWindowDesignSize, null, [small]), minWindowDesignSize);
    });

    test('a smaller screen: no larger than it, side by side', () {
      expect(reachableMinimum(wanted, small, [small]), small.size);
      expect(
        reachableMinimum(wanted, small, [const Rect.fromLTWH(0, 0, 2560, 900)]),
        const Size(2048, 900),
      );
    });

    test('two screens: the one that holds the window', () {
      expect(reachableMinimum(wanted, large.deflate(50), [small, large]), wanted);
      expect(
        reachableMinimum(wanted, const Rect.fromLTWH(300, 0, 1200, 700), [small, large]),
        small.size,
      );
    });

    test('screens unknown: unchanged', () => expect(reachableMinimum(wanted, small, []), wanted));
  });

  group('system exit request (Cmd+Q on macOS)', () {
    test('refused and routed through the normal quit', () async {
      final w = DesktopWindow.forTest();
      var asked = 0;
      w.onCloseRequested = () async {
        asked++;
        return false; // the user keeps playing
      };
      expect(await w.onExitRequested(), AppExitResponse.cancel);
      await Future<void>.delayed(Duration.zero);
      expect(asked, 1);
      // a second Cmd+Q while the dialog is open does not open another one
      w.onCloseRequested = () async {
        asked++;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return false;
      };
      expect(await w.onExitRequested(), AppExitResponse.cancel);
      expect(await w.onExitRequested(), AppExitResponse.cancel);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(asked, 2);
    });
  });
}
