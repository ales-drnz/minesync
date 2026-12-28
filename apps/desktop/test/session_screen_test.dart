// Session screen: main states (goldens), console with filters, search and
// command history, serious warnings, no session.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/l10n/l10n.dart';
import 'package:minesync_desktop/src/screens/common.dart' show ServerTabs;
import 'package:minesync_desktop/src/screens/screens.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support/app_harness.dart';
import 'support/finders.dart';
import 'support/session_fixtures.dart';

AppState sessionAppState(
  SessionController? s, {
  Map<String, Object?> prefs = const {},
  PortCheck? port,
}) => testState(
  prefs: prefs,
  setup: (a) {
    a.debugSetSession(s);
    a.debugSet(route: const SessionRoute('survival'));
    if (port != null) a.debugSet(spaces: hostedSpaces(port));
  },
);

/// Survival hosted by this PC (alice), with the hub's DNS name, the IP seen
/// by the hub and the port check.
List<SpaceSummary> hostedSpaces(PortCheck port) {
  final spaces = sampleSpaces();
  final sp = spaces.first;
  spaces[0] = SpaceSummary(
    id: sp.id,
    name: sp.name,
    profile: sp.profile,
    createdAt: sp.createdAt,
    head: sp.head,
    dnsName: 'zerotier.survival.internal',
    lock: LockHolder(
      memberId: sampleMe.id,
      name: sampleMe.name,
      since: at(17, 30).millisecondsSinceEpoch,
      lastBeat: at(18, 3).millisecondsSinceEpoch,
      stale: false,
      ip: '192.0.2.10',
      portCheck: port,
      info: const LockInfo(action: 'play', players: ['alice', 'bob', 'carol'], port: 25565),
    ),
  );
  return spaces;
}

final reachablePort = PortCheck(
  state: PortState.reachable,
  port: 25565,
  checkedAt: at(18, 3).millisecondsSinceEpoch,
);

Finder _pill(String label) =>
    find.byWidgetPredicate((w) => w is MsPill && w.label == label, description: 'pill "$label"');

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
      dprs: const [1.0],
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
      dprs: const [1.0],
    );
    expect(
      find.byWidgetPredicate((w) => w is MsPill && w.label == 'Aggiornamento 18%'),
      findsOneWidget,
    );
    expect(msTextContaining('file 2140 di 7911'), findsOneWidget);
    // 6 GB at 900 KiB/s: in hours and minutes, not in seconds
    expect(msText(RegExp(r'^circa \d+ h \d+ min$')), findsOneWidget);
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

  testWidgets('no session on this server', (t) async {
    // without a session the server overview comes back
    await pumpApp(t, sessionAppState(null));
    expect(find.byType(ServerScreen), findsOneWidget);
  });

  testWidgets('console: filters by level and search', (t) async {
    final s = sampleSession();
    await pumpApp(t, sessionAppState(s), size: const Size(1280, 1500));
    expect(find.text('bob joined the game'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Errori 1').first);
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
    expect(find.text('zerotier.survival.internal'), findsOneWidget);
    expect(msText('192.0.2.10:25565'), findsWidgets);
    expect(_pill('Porta raggiungibile'), findsOneWidget);
    expect(find.text('porta 25565 verificata dall\'hub 1 min fa'), findsOneWidget);
    expect(msButton('Riprova'), findsOneWidget);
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
    expect(_pill('Porta chiusa'), findsOneWidget);
    expect(find.textContaining('Controlla il firewall'), findsOneWidget);
    a.debugSet(spaces: hostedSpaces(const PortCheck(state: PortState.pending, port: 25565)));
    await t.pump();
    expect(_pill('Verifica della porta…'), findsOneWidget);
    final retry = t.widget<MsButton>(msButton('Riprova'));
    expect(retry.onPressed, isNull);
  });

  testWidgets('without DNS and without a hub session: the interfaces of this PC', (t) async {
    await pumpApp(t, sessionAppState(sampleSession()), size: const Size(1280, 1500));
    expect(find.text('192.0.2.10:25565'), findsOneWidget);
    expect(_pill('Porta raggiungibile'), findsNothing);
  });

  test('Riprova refused by the hub (409/429): gentle notices, the rest is an error', () {
    final s = AppStrings(Lang.it);
    (String, MsToastTone) of(ErrorCode c) => portRetryNotice(s, ApiError(c, ''));
    expect(of(ErrorCode.rateLimited), (
      'Verifica appena eseguita. Attendi qualche secondo.',
      MsToastTone.warn,
    ));
    expect(of(ErrorCode.notLocked).$2, MsToastTone.warn);
    expect(of(ErrorCode.featureOff), (
      'Verifica della porta disattivata sull\'hub.',
      MsToastTone.warn,
    ));
    expect(of(ErrorCode.forbidden).$2, MsToastTone.err);
    expect(portRetryNotice(s, const HubUnreachable('x')).$2, MsToastTone.err);
  });

  testWidgets('in English', (t) async {
    final a = sessionAppState(sampleSession());
    a.config.lang = 'en';
    await pumpApp(t, a, size: const Size(1280, 1500));
    expect(find.text('Survival running on this PC'), findsOneWidget);
    expect(find.bySemanticsLabel('Stop and save'), findsWidgets);
  });
}
