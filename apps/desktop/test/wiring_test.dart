// Wiring between the frame, the update and closing the window.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/dialogs/update_dialog.dart';
import 'package:minesync_desktop/src/platform/platform.dart';
import 'package:minesync_desktop/src/platform/tray_status.dart';
import 'package:ms_ui/ms_ui.dart';

import 'home_test.dart' show homeSpaces, homeState, savingSpaces;
import 'support/app_harness.dart';

final class _Updates extends ChangeNotifier implements UpdateService {
  @override
  String? ready;
  @override
  String? downloading;
  @override
  double? progress;
  @override
  Future<void> loadStaged() async {}
  int restarts = 0;
  @override
  Future<void> check(Uri hub) async {}
  @override
  Future<void> restart() async => restarts++;
}

final class _Window implements WindowService {
  Future<bool> Function()? handler;
  @override
  set onCloseRequested(Future<bool> Function()? h) => handler = h;
  @override
  Future<void> minimize() async {}
  @override
  Future<void> toggleMaximize() async {}
  @override
  Future<void> hide() async {}
  @override
  Future<void> show() async {}
  @override
  Future<void> startDragging() async {}
  @override
  Future<void> setMinimumSize(Size size) async {}
  @override
  Future<void> quitNow() async {}
}

PlatformServices _platform(_Updates u, _Window w) {
  final inert = PlatformServices.inert();
  return PlatformServices(
    window: w,
    tray: inert.tray,
    notifications: inert.notifications,
    autostart: inert.autostart,
    updates: u,
  );
}

void main() {
  setUpAll(loadFonts);

  testWidgets('"Riavvia per" chip and update dialog', (t) async {
    final u = _Updates();
    final w = _Window();
    await pumpApp(t, testState(), platform: _platform(u, w));
    expect(find.byType(MsChip), findsNothing);
    u
      ..ready = '0.1.1'
      ..notifyListeners();
    await t.pump();
    expect(find.bySemanticsLabel(RegExp('Riavvia per 0.1.1')), findsWidgets);
    await t.tap(find.bySemanticsLabel(RegExp('Riavvia per 0.1.1')).first);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.bySemanticsLabel(RegExp('^Riavvia')).last);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(u.restarts, 1);
  });

  testWidgets('dialog at startup; «Non ora» holds until the next version', (t) async {
    final u = _Updates()..ready = '0.1.5';
    final w = _Window();
    final s = testState();
    await pumpApp(t, s, platform: _platform(u, w));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    final dialog = find.byType(UpdateReadyDialog);
    // first check at startup: dialog in the center
    s.requestUpdatePrompt(explicit: false);
    await settle();
    expect(dialog, findsOneWidget);
    await t.tap(find.bySemanticsLabel('Non ora').first);
    await settle();
    expect(dialog, findsNothing);
    expect(s.updateLater, '0.1.5');
    // the notification stays at the top
    expect(find.bySemanticsLabel(RegExp('Riavvia per 0.1.5')), findsWidgets);
    // another start with the same version: no dialog
    s.requestUpdatePrompt(explicit: false);
    await settle();
    expect(dialog, findsNothing);
    // «Check now» in the settings: the dialog comes back
    s.requestUpdatePrompt(explicit: true);
    await settle();
    expect(dialog, findsOneWidget);
    await t.tap(find.bySemanticsLabel('Non ora').first);
    await settle();
    // an even newer version comes out: at startup the dialog comes back
    u
      ..ready = '0.1.6'
      ..notifyListeners();
    s.requestUpdatePrompt(explicit: false);
    await settle();
    expect(dialog, findsOneWidget);
    await t.tap(find.bySemanticsLabel('Riavvia ora').first);
    await settle();
    expect(u.restarts, 1);
  });

  testWidgets('dialog at startup while downloading: then «Riavvia ora» gets enabled', (t) async {
    final u = _Updates()..downloading = '0.1.7';
    final w = _Window();
    final s = testState();
    await pumpApp(t, s, platform: _platform(u, w));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    s.requestUpdatePrompt(explicit: false);
    await settle();
    final dialog = find.byType(UpdateReadyDialog);
    expect(dialog, findsOneWidget);
    expect(t.widget<UpdateReadyDialog>(dialog).stage, UpdateStage.downloading);
    expect(find.textContaining('È disponibile MineSync 0.1.7'), findsOneWidget);
    // the restart does nothing until it is ready
    await t.tap(find.bySemanticsLabel('Riavvia ora').first, warnIfMissed: false);
    await settle();
    expect(u.restarts, 0);
    u
      ..progress = 0.5
      ..notifyListeners();
    await settle();
    expect(t.widget<UpdateReadyDialog>(dialog).progress, 0.5);
    u
      ..downloading = null
      ..progress = null
      ..ready = '0.1.7'
      ..notifyListeners();
    await settle();
    expect(t.widget<UpdateReadyDialog>(dialog).stage, UpdateStage.ready);
    await t.tap(find.bySemanticsLabel('Riavvia ora').first);
    await settle();
    expect(u.restarts, 1);
  });

  testWidgets('closing the window goes through the app confirmation', (t) async {
    final w = _Window();
    await pumpApp(t, testState(), platform: _platform(_Updates(), w));
    expect(w.handler, isNotNull);
    // without a session it closes right away
    expect(await w.handler!(), isTrue);
  });

  test('tray: someone who is only saving is not playing', () {
    final s = homeState()..debugSet(spaces: savingSpaces());
    s.config.hub = 'https://hub.example';
    final (_, menu) = trayContent(s, onOpen: () {}, onQuit: () {});
    expect(
      menu.map((a) => a.label),
      contains('Survival: ${homeSpaces().first.lock!.name}, salvataggio'),
    );
  });
}
