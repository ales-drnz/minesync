// First run: welcome, invalid address, hub that does not answer or does not
// recognize the PC, hub that answers (nothing saved before "Inizia").
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';

import 'support/app_harness.dart';
import 'support/finders.dart';

AppState firstRunState() => testState(
  setup: (s) => s.debugSet(connection: Connection.none, route: const FirstRunRoute()),
);

void main() {
  setUpAll(loadFonts);

  testWidgets('invalid address', (t) async {
    await pumpApp(t, firstRunState());
    expect(msText('Benvenuto'), findsOneWidget);
    await t.tap(msButton('Connetti'));
    await t.pump();
    expect(msTextContaining('Indirizzo non valido'), findsOneWidget);
  });

  testWidgets('hub that does not answer: error with what to do, nothing saved', (t) async {
    final s = firstRunState()
      ..debugProbeHub = (_) async => throw const HubUnreachable('connessione rifiutata');
    await pumpApp(t, s);
    await t.enterText(find.byType(EditableText), '192.0.2.10:8084');
    await t.tap(msButton('Connetti'));
    await t.pump();
    expect(msText('Hub non raggiungibile'), findsOneWidget);
    expect(msText('Cosa fare'), findsOneWidget);
    expect(s.config.hub, isNull);
    await t.tap(msButton('Cambia indirizzo'));
    await t.pump();
    expect(msText('Benvenuto'), findsOneWidget);
  });

  testWidgets('the hub does not recognize the PC: you are not in the ZeroTier network', (t) async {
    final s = firstRunState()
      ..debugProbeHub = (_) async =>
          throw const ApiError(ErrorCode.unauthenticated, 'unknown address');
    await pumpApp(t, s);
    await t.enterText(find.byType(EditableText), '192.0.2.10');
    await t.tap(msButton('Connetti'));
    await t.pump();
    expect(msText('PC non presente nella rete ZeroTier'), findsOneWidget);
  });

  testWidgets('connected: hello, waiting servers, nothing saved before Inizia', (t) async {
    final s = firstRunState()..debugProbeHub = (_) async => (sampleHub(), sampleSpaces());
    await pumpApp(t, s);
    await t.enterText(find.byType(EditableText), '192.0.2.10:8084');
    await t.tap(msButton('Connetti'));
    await t.pump();
    expect(msText('Ciao, alice'), findsOneWidget);
    expect(msText('3 server disponibili'), findsOneWidget);
    expect(msButton('Inizia'), findsOneWidget);
    expect(s.config.hub, isNull);
  });

  testWidgets('first run: golden', (t) async {
    await expectAppGolden(t, 'first_run', firstRunState());
  });

  testWidgets('first run, error: golden', (t) async {
    final s = firstRunState()
      ..debugProbeHub = (_) async =>
          throw const ApiError(ErrorCode.unauthenticated, 'unknown address');
    await pumpApp(t, s);
    await t.enterText(find.byType(EditableText), '192.0.2.10:8084');
    await t.tap(msButton('Connetti'));
    await t.pump();
    await expectAppGolden(t, 'first_run_error', s, dprs: [1.0]);
  });

  testWidgets('first run, connected: golden', (t) async {
    final s = firstRunState()..debugProbeHub = (_) async => (sampleHub(), sampleSpaces());
    await pumpApp(t, s);
    await t.enterText(find.byType(EditableText), '192.0.2.10:8084');
    await t.tap(msButton('Connetti'));
    await t.pump();
    await expectAppGolden(t, 'first_run_connected', s);
  });
}
