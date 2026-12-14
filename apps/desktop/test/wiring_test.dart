// Collegamenti tra cornice, aggiornamento e chiusura della finestra.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/dialogs/app_dialogs.dart' show UpdateReadyDialog, UpdateStage;
import 'package:minesync_desktop/src/platform/platform.dart';
import 'package:ms_ui/ms_ui.dart';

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
  Future<bool> get isMaximized async => false;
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

  testWidgets('chip "Riavvia per" e dialogo di aggiornamento', (t) async {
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

  testWidgets('dialogo all\'avvio; «Non ora» vale fino alla versione dopo', (t) async {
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
    // primo controllo dell'avvio: dialogo al centro
    s.requestUpdatePrompt(explicit: false);
    await settle();
    expect(dialog, findsOneWidget);
    await t.tap(find.bySemanticsLabel('Non ora').first);
    await settle();
    expect(dialog, findsNothing);
    expect(s.updateLater, '0.1.5');
    // resta la notifica in alto
    expect(find.bySemanticsLabel(RegExp('Riavvia per 0.1.5')), findsWidgets);
    // un altro avvio con la stessa versione: niente dialogo
    s.requestUpdatePrompt(explicit: false);
    await settle();
    expect(dialog, findsNothing);
    // «Controlla ora» nelle impostazioni: il dialogo torna
    s.requestUpdatePrompt(explicit: true);
    await settle();
    expect(dialog, findsOneWidget);
    await t.tap(find.bySemanticsLabel('Non ora').first);
    await settle();
    // esce una versione ancora più nuova: all'avvio il dialogo torna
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

  testWidgets('dialogo all\'avvio durante lo scaricamento: poi «Riavvia ora» si abilita', (
    t,
  ) async {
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
    // il riavvio non fa niente finché non è pronto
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

  testWidgets('la chiusura della finestra passa dalla conferma dell\'app', (t) async {
    final w = _Window();
    await pumpApp(t, testState(), platform: _platform(_Updates(), w));
    expect(w.handler, isNotNull);
    // senza sessione si chiude subito
    expect(await w.handler!(), isTrue);
  });
}
