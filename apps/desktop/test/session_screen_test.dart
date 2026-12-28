// Session screen: main states (goldens), console with filters, search and
// command history, serious warnings, no session.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/l10n/l10n.dart';
import 'package:minesync_desktop/src/screens/server/server_screen.dart';
import 'package:minesync_desktop/src/screens/server/server_tabs.dart';
import 'package:minesync_desktop/src/screens/session/session_panels.dart';
import 'package:minesync_desktop/src/screens/session/session_screen.dart';
import 'package:minesync_desktop/src/state/app_route.dart';
import 'package:minesync_desktop/src/state/session_state.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support/app_harness.dart';
import 'support/finders.dart';
import 'support/session_fixtures.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('server tabs in the same place in session and in overview', (t) async {
    final a = sessionAppState(sampleSession(), port: reachablePort);
    await pumpApp(t, a, size: const Size(1280, 1500));
    final inSession = t.getRect(find.byType(ServerTabs));
    a.debugSet(route: const ServerRoute('creativo'));
    await t.pump();
    expect(find.byType(SessionScreen), findsNothing);
    expect(t.getRect(find.byType(ServerTabs)), inSession);
  });

  testWidgets(
    'Gioca almost together: whoever arrives later goes back to the server, without error',
    (t) async {
      final s = SessionController(
        client: HubClient(Uri.parse('http://192.0.2.1:8084/')),
        space: 'survival',
        name: 'Survival',
        folder: '/home/alice/MineSync/survival',
        me: 'alice',
        clock: () => sampleNow,
      );
      addTearDown(() {
        s.client.close(force: true);
        s.dispose();
      });
      s.debugSet(
        phase: SessionPhase.failed,
        error: const ApiError(
          ErrorCode.locked,
          'space survival is locked by bob',
          details: {
            'lock': {'name': 'bob'},
          },
        ),
      );
      final a = sessionAppState(s);
      await pumpApp(t, a, size: const Size(1280, 1500));
      await t.pump(const Duration(milliseconds: 400));
      expect(msText('Impossibile avviare Survival'), findsNothing);
      expect(msText('Nessuna modifica'), findsNothing);
      expect(a.route, const ServerRoute('survival'));
      expect(a.session, isNull);
      expect(
        find.textContaining('bob ha avviato il server un attimo prima', findRichText: true),
        findsOneWidget,
      );
      await t.pump(const Duration(seconds: 10));
    },
  );

  testWidgets('in game: golden', (t) async {
    await expectAppGolden(
      t,
      'session_running',
      sessionAppState(sampleSession(), port: reachablePort),
      size: const Size(1280, 1500),
    );
  });

  testWidgets('upload to the hub: light golden', (t) async {
    final s = sampleSession(
      setup: (s) => s.debugSet(
        upload: const UploadInfo(done: 17 << 20, total: 38 << 20, bytesPerSecond: 2400 << 10),
        lagMs: 2300,
      ),
    );
    await expectAppGolden(
      t,
      'session_uploading_light',
      sessionAppState(s, prefs: const {'theme': 'light'}),
      size: const Size(1280, 1500),
    );
  });

  testWidgets('download of updates: percentage, bytes, speed, files, golden', (t) async {
    final s = sampleSession(
      phase: SessionPhase.syncing,
      setup: (s) => s.debugSet(
        download: const UploadInfo(
          done: 1300 << 20,
          total: 7400 << 20,
          bytesPerSecond: 900 << 10,
          files: 2140,
          totalFiles: 7911,
        ),
      ),
    );
    await expectAppGolden(
      t,
      'session_downloading',
      sessionAppState(s),
      size: const Size(1280, 1500),
    );
    expect(msState('Aggiornamento'), findsOneWidget);
    expect(msText('17%'), findsOneWidget);
    expect(msTextContaining('1,3 GB di 7,2 GB, 900 KB/s'), findsOneWidget);
    expect(msTextContaining('file 2140 di 7911'), findsOneWidget);
    // 6 GB at 900 KiB/s: in hours and minutes, not in seconds
    expect(msText(RegExp(r'circa \d+ h \d+ min')), findsOneWidget);
  });

  test('the download is followed from the engine and disappears outside «Aggiornamento»', () {
    final s = sampleSession(phase: SessionPhase.syncing);
    s.debugProgress(
      const SyncProgress('download', done: 10 << 20, total: 40 << 20, files: 3, totalFiles: 9),
    );
    expect(s.download?.fraction, closeTo(0.25, 0.001));
    expect((s.download?.files, s.download?.totalFiles), (3, 9));
    s.debugSet(phase: SessionPhase.starting);
    s.debugProgress(const SyncProgress('scan'));
    expect(s.download, isNull, reason: 'outside the update phase');
  });

  testWidgets('lock lost: server stopped, golden', (t) async {
    final s = sampleSession(
      phase: SessionPhase.ended,
      setup: (s) => s.debugSet(alerts: {'lockLost'}, alertAt: at(18, 44)),
    );
    await expectAppGolden(t, 'session_lock_lost', sessionAppState(s), size: const Size(1280, 1500));
  });

  testWidgets('stop in progress and hub unreachable: golden', (t) async {
    final s = sampleSession(
      phase: SessionPhase.stopping,
      setup: (s) => s.debugSet(hubUnreachable: true, alerts: {'hubDiskFull'}),
    );
    await expectAppGolden(t, 'session_stopping', sessionAppState(s), size: const Size(1280, 1500));
  });

  testWidgets('in game: who is online, last and next save, server data and notices', (t) async {
    final s = sampleSession();
    await pumpApp(t, sessionAppState(s, port: reachablePort), size: const Size(1280, 1500));
    expect(msText('Survival in esecuzione su questo PC'), findsOneWidget);
    for (final p in ['alice', 'bob', 'carol']) {
      expect(find.byWidgetPredicate((w) => w is MsListRow && w.title == p), findsOneWidget);
    }
    expect(msText('3 / 10'), findsOneWidget);
    expect(msText(RegExp(r'^tra \d+:\d\d$')), findsOneWidget);
    final facts = t.widgetList<MsFacts>(find.byType(MsFacts)).expand((f) => f.facts);
    expect({for (final f in facts) f.term: f.value}, containsPair('Java', '21.0.5'));
    expect(msTextContaining('Le modifiche locali sono sull\'hub'), findsOneWidget);
    expect(t.widget<MsButton>(msButton('Salva ora')).onPressed, isNotNull);
    expect(t.widget<MsButton>(msButton('Arresta e salva')).onPressed, isNotNull);
  });

  testWidgets('upload to the hub: percentage and bytes, the game can still be stopped', (t) async {
    final s = sampleSession(
      setup: (s) => s.debugSet(
        upload: const UploadInfo(done: 17 << 20, total: 38 << 20, bytesPerSecond: 2400 << 10),
        lagMs: 2300,
      ),
    );
    await pumpApp(t, sessionAppState(s), size: const Size(1280, 1500));
    expect(msState('Caricamento'), findsOneWidget);
    // 44.7: rounded down everywhere
    expect(msText('44%'), findsOneWidget);
    expect(msTextContaining('17 MB di 38 MB'), findsOneWidget);
    expect(find.textContaining('Server sovraccarico', findRichText: true), findsOneWidget);
    expect(t.widget<MsButton>(msButton('Salva ora')).onPressed, isNull);
    expect(t.widget<MsButton>(msButton('Arresta e salva')).onPressed, isNotNull);
  });

  testWidgets('lock lost: what is safe, details to copy, back to the server', (t) async {
    final copied = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copied.add((c.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(
      () =>
          t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final s = sampleSession(
      phase: SessionPhase.ended,
      setup: (s) => s.debugSet(alerts: {'lockLost'}, alertAt: at(18, 44)),
    );
    final a = sessionAppState(s);
    await pumpApp(t, a, size: const Size(1280, 1500));
    final alert = t.widget<MsAlert>(
      find.byWidgetPredicate(
        (w) => w is MsAlert && w.title == 'Controllo di Survival perso: server arrestato',
      ),
    );
    final facts = {for (final f in (alert.body! as MsFacts).facts) f.term: f.value};
    expect(facts['Al sicuro sull\'hub'], contains('tutto fino al salvataggio delle 18:35'));
    expect(facts['Solo su questo PC'], contains(s.folder));
    expect(facts['Cosa fare'], contains('non riavviare'));
    await t.tap(msButton('Copia dettagli'));
    await t.pump();
    expect(copied.single, allOf(contains('Survival (survival)'), contains('#131')));
    expect(msButton('Arresta e salva'), findsNothing);
    await t.tap(msButton('Torna al server'));
    await t.pump();
    expect(a.route, const ServerRoute('survival'));
    expect(a.session, isNull);
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('stop in progress with the hub gone and full: nothing left to press', (t) async {
    final s = sampleSession(
      phase: SessionPhase.stopping,
      setup: (s) => s.debugSet(hubUnreachable: true, alerts: {'hubDiskFull'}),
    );
    await pumpApp(t, sessionAppState(s), size: const Size(1280, 1500));
    expect(msText('Chiusura di Survival…'), findsOneWidget);
    expect(
      [for (final w in t.widgetList<MsAlert>(find.byType(MsAlert))) w.title],
      containsAll([
        'Hub pieno: i salvataggi restano su questo PC',
        // the game does not go on
        'Hub non raggiungibile',
      ]),
    );
    expect(t.widget<MsButton>(msButton('Arresto…')).onPressed, isNull);
    expect(t.widget<MsButton>(msButton('Salva ora')).onPressed, isNull);
  });

  testWidgets('last save not uploaded: it stays on the page, with what to do', (t) async {
    for (final phase in [SessionPhase.ended, SessionPhase.failed]) {
      final s = sampleSession(
        phase: phase,
        setup: (s) => s.debugSet(notices: [SessionNoticeEntry(at(18, 41), 'finalPushFailed')]),
      );
      await pumpApp(t, sessionAppState(s), size: const Size(1280, 1500));
      final alert = t.widget<MsAlert>(find.byType(MsAlert));
      expect((alert.tone, alert.title), (MsTone.error, 'Ultimo salvataggio non caricato'));
      expect(msText('Survival arrestato'), findsOneWidget);
      // the hub still holds it for this player
      expect(msTextContaining('di nuovo libero'), findsNothing);
      expect(msTextContaining('Mondo salvato'), findsNothing);
    }
  });

  testWidgets('server deleted: nothing of it is safe on the hub', (t) async {
    final s = sampleSession(
      phase: SessionPhase.ended,
      setup: (s) => s.debugSet(alerts: {'spaceGone'}, alertAt: at(18, 44)),
    );
    await pumpApp(t, sessionAppState(s), size: const Size(1280, 1500));
    expect(msText('Al sicuro sull\'hub'), findsNothing);
    expect(msTextContaining('il mondo intero, nella cartella'), findsOneWidget);
  });

  testWidgets('closed too many times: not «unable to start»', (t) async {
    final s = sampleSession(phase: SessionPhase.failed);
    await pumpApp(t, sessionAppState(s), size: const Size(1280, 1500));
    expect(msText('Survival arrestato'), findsOneWidget);
    expect(msTextContaining('Troppe chiusure impreviste'), findsOneWidget);
  });

  testWidgets('a save while playing does not move the phases', (t) async {
    final s = sampleSession();
    await pumpApp(t, sessionAppState(s), size: const Size(1280, 1500));
    int step() => t.widget<MsSteps>(find.byType(MsSteps)).current;
    for (final (phase, at) in [
      (SessionPhase.running, 2),
      (SessionPhase.saving, 2),
      (SessionPhase.stopping, 3),
      (SessionPhase.finalPush, 4),
      (SessionPhase.ended, 5),
    ]) {
      s.debugSet(phase: phase);
      await t.pump();
      expect(step(), at, reason: '$phase');
    }
  });

  testWidgets('small windows, large text, long names: nothing overflows', (t) async {
    final s = SessionController(
      client: HubClient(Uri.parse('http://192.0.2.1:8084/')),
      space: 'survival',
      name: 'Il mondo condiviso del venerdì sera con gli amici di sempre',
      folder: '/home/alice/Documenti/MineSync/il-mondo-condiviso-del-venerdi-sera',
      me: 'alice',
      clock: () => sampleNow,
    );
    addTearDown(() {
      s.client.close(force: true);
      s.dispose();
    });
    s.debugSet(
      startedAt: at(17, 29),
      runningSince: at(17, 30),
      console: sampleConsole(),
      players: {for (var i = 0; i < 20; i++) 'un_nome_lungo_$i': at(17, 31)},
      upload: const UploadInfo(done: 17 << 20, total: 38 << 20, bytesPerSecond: 2400 << 10),
      lagMs: 2300,
    );
    final a = sessionAppState(s, port: reachablePort);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    for (final size in const [Size(1440, 900), Size(1024, 700), Size(720, 560)]) {
      await pumpApp(t, a, size: size);
      for (final (phase, alerts) in [
        (SessionPhase.running, <String>{}),
        (SessionPhase.ended, {'lockLost'}),
      ]) {
        s.debugSet(phase: phase, alerts: alerts);
        await t.pump(const Duration(seconds: 1));
        expect(t.takeException(), isNull, reason: '$size $phase');
      }
    }
  });

  testWidgets('no session on this server', (t) async {
    // without a session the server overview comes back
    await pumpApp(t, sessionAppState(null));
    expect(find.byType(ServerScreen), findsOneWidget);
  });

  testWidgets('console: filters by level and search', (t) async {
    final s = sampleSession();
    await pumpApp(t, sessionAppState(s), size: const Size(1280, 1500));
    expect(find.text('bob joined the game'), findsOneWidget);
    await t.tap(msText('Errori'));
    await t.pump();
    expect(find.text('bob joined the game'), findsNothing);
    expect(find.textContaining('Failed to load contraption'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Tutto').first);
    await t.pump();
    await t.enterText(find.bySemanticsLabel('Cerca nella console'), 'bob');
    await t.pump();
    expect(find.text('3 risultati'), findsOneWidget);
    final lines = t.widget<MsConsole>(find.byType(MsConsole)).lines;
    expect(lines.where((l) => l.match), hasLength(3));
  });

  testWidgets('console: sending a command and history with the arrows', (t) async {
    final s = sampleSession();
    await pumpApp(t, sessionAppState(s), size: const Size(1280, 1500));
    final input = find.bySemanticsLabel('Comando per il server');
    await t.enterText(input, 'say ciao');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(s.commandHistory, ['say ciao']);
    expect(s.console.last.text, '> say ciao');
    // after Enter the field stays active: the next command is typed right away
    final editable = find
        .descendant(of: find.byType(MsConsole), matching: find.byType(EditableText))
        .last;
    expect(t.widget<EditableText>(editable).focusNode.hasFocus, isTrue);
    await t.enterText(input, 'list');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(s.commandHistory, ['say ciao', 'list']);
    expect(t.widget<EditableText>(editable).focusNode.hasFocus, isTrue);
    await t.tap(input);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    final field = t.widget<EditableText>(
      find.descendant(of: find.byType(MsConsole), matching: find.byType(EditableText)).last,
    );
    expect(field.controller.text, 'list');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(field.controller.text, 'say ciao');
  });

  testWidgets('B-DNS-01 how friends join: fixed address, direct IP, port checked', (t) async {
    await pumpApp(
      t,
      sessionAppState(sampleSession(), port: reachablePort),
      size: const Size(1280, 1500),
    );
    expect(msText('zerotier.survival.internal'), findsOneWidget);
    expect(msText('192.0.2.10:25565'), findsWidgets);
    expect(msText('Porta raggiungibile'), findsOneWidget);
    expect(find.text('porta 25565 verificata dall\'hub 1 min fa'), findsOneWidget);
    expect(msButton('Ripeti la verifica della porta'), findsOneWidget);
  });

  testWidgets('port closed: explanation; being checked: no Riprova', (t) async {
    final a = sessionAppState(
      sampleSession(),
      port: PortCheck(
        state: PortState.blocked,
        port: 25565,
        checkedAt: at(18, 1).millisecondsSinceEpoch,
      ),
    );
    await pumpApp(t, a, size: const Size(1280, 1500));
    expect(msText('Porta chiusa'), findsOneWidget);
    expect(find.textContaining('Controlla il firewall'), findsOneWidget);
    a.debugSet(spaces: hostedSpaces(const PortCheck(state: PortState.pending, port: 25565)));
    await t.pump();
    expect(msText('Verifica della porta…'), findsOneWidget);
    final retry = t.widget<MsButton>(msButton('Ripeti la verifica della porta'));
    expect(retry.onPressed, isNull);
  });

  testWidgets('without DNS and without a hub session: the interfaces of this PC', (t) async {
    await pumpApp(t, sessionAppState(sampleSession()), size: const Size(1280, 1500));
    expect(msText('192.0.2.10:25565'), findsOneWidget);
    expect(msText('Porta raggiungibile'), findsNothing);
  });

  test('Riprova refused by the hub (409/429): gentle notices, the rest is an error', () {
    final s = AppStrings(Lang.it);
    MsToastData of(ErrorCode c) => portRetryNotice(s, ApiError(c, ''));
    expect(of(ErrorCode.rateLimited).text, 'Verifica appena eseguita. Attendi qualche secondo.');
    expect(of(ErrorCode.rateLimited).error, isFalse);
    expect(of(ErrorCode.notLocked).error, isFalse);
    expect(of(ErrorCode.featureOff).text, 'Verifica della porta disattivata sull\'hub.');
    expect(of(ErrorCode.featureOff).error, isFalse);
    expect(of(ErrorCode.forbidden).error, isTrue);
    expect(portRetryNotice(s, const HubUnreachable('x')).error, isTrue);
  });

  testWidgets('in English', (t) async {
    final a = sessionAppState(sampleSession());
    a.config.lang = 'en';
    await pumpApp(t, a, size: const Size(1280, 1500));
    expect(find.text('Survival running on this PC'), findsOneWidget);
    expect(find.bySemanticsLabel('Stop and save'), findsWidgets);
  });
}
