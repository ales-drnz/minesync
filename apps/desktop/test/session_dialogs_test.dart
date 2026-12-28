// Dialogs of a session: conflict, closing the app, EULA, missing Java, crash,
// session ended.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/dialogs/conflict_dialog.dart';
import 'package:minesync_desktop/src/dialogs/crash_dialog.dart';
import 'package:minesync_desktop/src/dialogs/eula_dialog.dart';
import 'package:minesync_desktop/src/dialogs/quit_dialog.dart';
import 'package:minesync_desktop/src/dialogs/session_ended_dialog.dart';
import 'package:minesync_desktop/src/dialogs/start_error_dialog.dart';
import 'package:minesync_desktop/src/platform/platform.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support/app_harness.dart';
import 'support/dialog_fixtures.dart';
import 'support/finders.dart';
import 'support/session_fixtures.dart';

const _facts = ConflictFacts(server: 'Survival', changed: 12, removed: 3, lastAuthor: 'bob, 21:40');

const _conflict = SyncException(
  SyncErrorKind.dirtyLocal,
  diverged: true,
  changed: ['world/level.dat'],
  base: 127,
  head: 131,
);

/// Remembers when it was shown and hidden.
final class _Window implements WindowService {
  final calls = <String>[];
  @override
  Future<void> show() async => calls.add('show');
  @override
  Future<void> hide() async => calls.add('hide');
  @override
  Object? noSuchMethod(Invocation i) => i.isSetter ? null : Future<void>.value();
}

void main() {
  setUpAll(loadFonts);

  group('conflict', () {
    testWidgets('the hub version comes first; Esc cancels', (t) async {
      await pumpApp(t, dialogApp());
      var r = showConflictDialog(dialogContext(t), _facts);
      await settleDialog(t);
      await t.tap(msText('Usa la versione dell\'hub'));
      await settleDialog(t);
      expect(await r, ConflictChoice.useHub);

      r = showConflictDialog(dialogContext(t), _facts);
      await settleDialog(t);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settleDialog(t);
      expect(await r, ConflictChoice.cancel);
    });

    testWidgets('mine: second confirmation, "go back" returns to the first', (t) async {
      await pumpApp(t, dialogApp());
      final r = showConflictDialog(dialogContext(t), _facts);
      var done = false;
      unawaited(r.then((_) => done = true));
      await settleDialog(t);
      await t.tap(msText('Carica le modifiche locali come nuova versione…'));
      await settleDialog(t);
      expect(find.text('Sostituire la versione dell\'hub per tutti?'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Torna indietro').first);
      await settleDialog(t);
      expect(done, isFalse);
      expect(find.text('Modifiche non salvate su questo PC'), findsOneWidget);
      await t.tap(msText('Carica le modifiche locali come nuova versione…'));
      await settleDialog(t);
      await t.tap(find.bySemanticsLabel('Carica le modifiche locali').first);
      await settleDialog(t);
      expect(await r, ConflictChoice.keepMine);
    });

    testWidgets('opened by the session; Annulla cancels the session', (t) async {
      final s = sampleSession(
        phase: SessionPhase.conflict,
        setup: (s) => s.debugSet(conflict: _conflict),
      );
      await pumpApp(t, dialogApp(session: s, route: const SessionRoute('survival')));
      await settleDialog(t);
      expect(find.byType(ConflictDialog), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Annulla').last);
      await settleDialog(t);
      expect(s.phase, SessionPhase.cancelled);
    });

    testWidgets('golden', (t) async {
      await dialogGolden(t, 'conflict', (c) => showConflictDialog(c, _facts));
    });

    testWidgets('golden, second confirmation', (t) async {
      await dialogGolden(
        t,
        'conflict_confirm',
        (c) => showConflictDialog(c, _facts),
        then: (t) => t.tap(msText('Carica le modifiche locali come nuova versione…')),
      );
    });
  });

  group('closing during a session', () {
    testWidgets('without a session it closes right away', (t) async {
      await pumpApp(t, dialogApp());
      expect(await confirmQuit(dialogContext(t)), isTrue);
    });

    testWidgets('with a session: clean stop; when time runs out it continues in the background', (
      t,
    ) async {
      final s = sampleSession();
      await pumpApp(t, dialogApp(session: s));
      final r = confirmQuit(dialogContext(t), max: const Duration(seconds: 2));
      await settleDialog(t);
      expect(find.byType(QuitDialog), findsOneWidget);
      expect(s.console.last.note, ConsoleNote.stopping);
      await t.pump(const Duration(seconds: 3));
      await settleDialog(t);
      // the final upload is not finished: no exit halfway
      expect(await r, isFalse);
    });

    testWidgets('final upload failed: the app does not close before it is read', (t) async {
      final s = sampleSession(phase: SessionPhase.finalPush);
      var done = false;
      await pumpApp(t, dialogApp(session: s));
      unawaited(
        showMsDialog<void>(
          context: dialogContext(t),
          builder: (_) => QuitDialog(
            session: s,
            autoStop: false,
            onDone: () => done = true,
            onBackground: () {},
          ),
        ),
      );
      await settleDialog(t);
      s.debugSet(
        phase: SessionPhase.ended,
        notices: [SessionNoticeEntry(at(18, 41), 'finalPushFailed')],
      );
      await settleDialog(t);
      expect(msText('Ultimo salvataggio non caricato'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settleDialog(t);
      expect(done, isFalse);
      await t.tap(msButton('Chiudi MineSync'));
      expect(done, isTrue);
    });

    testWidgets('continue in the background: the window hides, the app stays', (t) async {
      final s = sampleSession();
      await pumpApp(t, dialogApp(session: s));
      final r = confirmQuit(dialogContext(t), max: const Duration(seconds: 2));
      await settleDialog(t);
      await t.tap(find.bySemanticsLabel('Continua in background').first);
      await settleDialog(t);
      expect(await r, isFalse);
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('in the background the final upload fails: the window comes back to say it', (
      t,
    ) async {
      final s = sampleSession();
      final inert = PlatformServices.inert();
      final window = _Window();
      final app = testState(
        platform: PlatformServices(
          window: window,
          tray: inert.tray,
          notifications: inert.notifications,
          autostart: inert.autostart,
          updates: inert.updates,
        ),
        setup: (a) => a.debugSetSession(s),
      );
      var finished = false;
      await pumpApp(t, app);
      final r = confirmQuit(dialogContext(t), onFinishedInBackground: () => finished = true);
      await settleDialog(t);
      await t.tap(msButton('Continua in background'));
      await settleDialog(t);
      expect(await r, isFalse);
      expect(window.calls, ['show', 'hide']);
      s.debugSet(
        phase: SessionPhase.ended,
        notices: [SessionNoticeEntry(at(18, 41), 'finalPushFailed')],
      );
      await settleDialog(t);
      expect(window.calls, ['show', 'hide', 'show']);
      expect(msText('Ultimo salvataggio non caricato'), findsOneWidget);
      expect(finished, isFalse);
      await t.tap(msButton('Chiudi MineSync'));
      await settleDialog(t);
      expect(finished, isTrue);
      await t.pump(const Duration(minutes: 2));
    });

    testWidgets('golden', (t) async {
      final s = sampleSession(
        phase: SessionPhase.finalPush,
        setup: (s) => s.debugSet(
          upload: const UploadInfo(done: 17 << 20, total: 38 << 20, bytesPerSecond: 2 << 20),
        ),
      );
      await dialogGolden(
        t,
        'quit',
        (c) => showMsDialog<void>(
          context: c,
          builder: (_) =>
              QuitDialog(session: s, autoStop: false, onDone: () {}, onBackground: () {}),
        ),
      );
    });
  });

  group('EULA', () {
    testWidgets('asked by the session: Accetto answers yes', (t) async {
      final s = sampleSession(
        phase: SessionPhase.starting,
        setup: (s) => s.debugSet(prompt: SessionPrompt.eula),
      );
      await pumpApp(t, dialogApp(session: s, route: const SessionRoute('survival')));
      await settleDialog(t);
      expect(find.byType(EulaDialog), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Accetto e avvio').first);
      await settleDialog(t);
      expect(s.prompt, isNull);
      expect(find.byType(EulaDialog), findsNothing);
    });

    testWidgets('golden', (t) async {
      await dialogGolden(t, 'eula', (c) => showEulaDialog(c, server: 'Survival'));
    });
  });

  testWidgets('Java missing: golden', (t) async {
    await dialogGolden(
      t,
      'java_missing',
      (c) => showStartError(c, server: 'Survival', error: const JavaMissing(21), freed: true),
    );
  });

  testWidgets('start failed: the server is free only if it was given back', (t) async {
    for (final freed in [true, false]) {
      await pumpApp(t, dialogApp());
      unawaited(
        showStartError(
          dialogContext(t),
          server: 'Survival',
          error: const JavaMissing(21),
          freed: freed,
        ),
      );
      await settleDialog(t);
      expect(
        msTextContaining('Il server è di nuovo libero'),
        freed ? findsOneWidget : findsNothing,
      );
      await t.tap(msButton('Vai al server'));
      await settleDialog(t);
    }
  });

  testWidgets('Java missing: nothing was touched, retry or go to the server', (t) async {
    for (final (label, action) in [
      ('Vai al server', StartErrorAction.server),
      ('Riprova', StartErrorAction.retry),
    ]) {
      await pumpApp(t, dialogApp());
      final r = showStartError(
        dialogContext(t),
        server: 'Survival',
        error: const JavaMissing(21),
        freed: true,
      );
      await settleDialog(t);
      expect(msText('Manca Java 21'), findsOneWidget);
      expect(find.textContaining('Nessuna modifica', findRichText: true), findsWidgets);
      await t.tap(msButton(label));
      await settleDialog(t);
      expect(await r, action);
    }
  });

  testWidgets('crash with restart: last errors, memory advice, «Non riavviare»', (t) async {
    await pumpApp(t, dialogApp());
    final r = showCrashDialog(
      dialogContext(t),
      server: 'Survival',
      crash: CrashInfo(
        at: at(18, 51, 2),
        restarting: true,
        attempt: 1,
        maxAttempts: 2,
        lastErrors: const ['java.lang.OutOfMemoryError: Java heap space'],
        savedN: 132,
      ),
    );
    await settleDialog(t);
    expect(msTextContaining('tentativo 1 di 2'), findsOneWidget);
    expect(find.textContaining('OutOfMemoryError', findRichText: true), findsOneWidget);
    expect(msTextContaining('aumenta la memoria'), findsOneWidget);
    await t.tap(msButton('Non riavviare'));
    await settleDialog(t);
    expect(await r, CrashAction.dontRestart);
  });

  testWidgets('session ended: duration, players, last save; «Gioca ancora»', (t) async {
    final s = sampleSession(phase: SessionPhase.ended);
    await pumpApp(t, dialogApp(session: s));
    final r = showSessionEnded(dialogContext(t), s);
    await settleDialog(t);
    final facts = t.widget<MsFacts>(
      find.descendant(of: find.byType(SessionEndedDialog), matching: find.byType(MsFacts)),
    );
    final values = {for (final f in facts.facts) f.term: f.value};
    expect(values['Ultimo salvataggio'], '18:35');
    expect(values['Durata'], isNotNull);
    await t.tap(msButton('Gioca ancora'));
    await settleDialog(t);
    expect(await r, isTrue);
  });

  testWidgets('the safe button has the focus: Enter changes nothing', (t) async {
    Future<Object?> enter(Future<Object?> Function(BuildContext) open) async {
      await pumpApp(t, dialogApp());
      final r = open(dialogContext(t));
      await settleDialog(t);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settleDialog(t);
      return r;
    }

    CrashInfo crash({required bool restarting}) => CrashInfo(
      at: at(18, 51),
      restarting: restarting,
      attempt: 1,
      maxAttempts: 2,
      lastErrors: const [],
    );
    expect(await enter((c) => showConflictDialog(c, _facts)), ConflictChoice.cancel);
    expect(
      await enter((c) => showCrashDialog(c, server: 'S', crash: crash(restarting: true))),
      CrashAction.console,
    );
    expect(
      await enter((c) => showCrashDialog(c, server: 'S', crash: crash(restarting: false))),
      CrashAction.close,
    );
    expect(await enter((c) => showEulaDialog(c, server: 'S')), isFalse);
    expect(
      await enter((c) => showStartError(c, server: 'S', error: const JavaMissing(21), freed: true)),
      StartErrorAction.close,
    );
  });

  testWidgets('session ended without the final upload: it says so, not «free»', (t) async {
    final s = sampleSession(
      phase: SessionPhase.ended,
      setup: (s) => s.debugSet(notices: [SessionNoticeEntry(at(18, 41), 'finalPushFailed')]),
    );
    await pumpApp(t, dialogApp(session: s));
    unawaited(showSessionEnded(dialogContext(t), s));
    await settleDialog(t);
    expect(msText('Ultimo salvataggio non caricato'), findsOneWidget);
    expect(msTextContaining('resta su questo PC'), findsOneWidget);
    expect(msTextContaining('di nuovo libero'), findsNothing);
  });

  testWidgets('crash with restart: golden', (t) async {
    final crash = CrashInfo(
      at: at(18, 51, 2),
      restarting: true,
      attempt: 1,
      maxAttempts: 2,
      lastErrors: const [
        'Exception in server tick loop',
        'java.lang.OutOfMemoryError: Java heap space',
      ],
      savedN: 132,
    );
    await dialogGolden(t, 'crash', (c) => showCrashDialog(c, server: 'Survival', crash: crash));
  });

  testWidgets('repeated crashes: a single dialog, showing the last one', (t) async {
    CrashInfo crash(int attempt, {bool restarting = true}) => CrashInfo(
      at: at(18, 50 + attempt),
      restarting: restarting,
      attempt: attempt,
      maxAttempts: 2,
      lastErrors: const ['Incompatible mods found!'],
    );
    final latest = ValueNotifier<CrashInfo?>(crash(1));
    addTearDown(latest.dispose);
    await pumpApp(t, dialogApp());
    final r = showCrashDialog(
      dialogContext(t),
      server: 'Survival',
      crash: crash(1),
      latest: latest,
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(msTextContaining('alle 18:51'), findsOneWidget);
    latest.value = crash(3, restarting: false);
    await t.pump();
    expect(find.byType(CrashDialog), findsOneWidget);
    expect(msTextContaining('alle 18:51'), findsNothing);
    expect(msTextContaining('alle 18:53'), findsOneWidget);
    await t.tap(msButton('Chiudi'));
    await settleDialog(t);
    expect(await r, CrashAction.close);
    expect(find.byType(CrashDialog), findsNothing);
  });

  testWidgets('session ended: golden', (t) async {
    final s = sampleSession(phase: SessionPhase.ended);
    await dialogGolden(t, 'ended', (c) => showSessionEnded(c, s), state: dialogApp(session: s));
  });
}
