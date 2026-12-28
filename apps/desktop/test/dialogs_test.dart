// The other dialogs: update ready and hub cleanup.
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/dialogs/gc_dialog.dart';
import 'package:minesync_desktop/src/dialogs/update_dialog.dart';
import 'package:minesync_desktop/src/l10n/l10n.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support/app_harness.dart';
import 'support/dialog_fixtures.dart';
import 'support/finders.dart';
import 'support/session_fixtures.dart';

void main() {
  setUpAll(loadFonts);

  group('update ready', () {
    testWidgets('never during a session', (t) async {
      final s = sampleSession();
      await pumpApp(t, dialogApp(session: s));
      expect(await showUpdateReady(dialogContext(t), version: '0.1.1'), isFalse);
      await t.pump();
      expect(find.byType(UpdateReadyDialog), findsNothing);
    });

    testWidgets('restart now / not now', (t) async {
      await pumpApp(t, dialogApp());
      var r = showUpdateReady(dialogContext(t), version: '0.1.1');
      await settleDialog(t);
      await t.tap(find.bySemanticsLabel('Riavvia ora').first);
      await settleDialog(t);
      expect(await r, isTrue);
      r = showUpdateReady(dialogContext(t), version: '0.1.1');
      await settleDialog(t);
      await t.tap(find.bySemanticsLabel('Non ora').first);
      await settleDialog(t);
      expect(await r, isFalse);
    });

    testWidgets('golden', (t) async {
      await dialogGolden(
        t,
        'update',
        (c) => showUpdateReady(
          c,
          version: '0.1.1',
          notes: const ['Console più veloce con molte righe', 'Test della porta più affidabile'],
        ),
      );
    });
  });

  group('hub cleanup (admin)', () {
    GcPreview preview(int keep) => GcPreview(
      keep: keep,
      now: 400,
      // with 50 there is nothing to remove
      after: keep == 50 ? 400 : keep * 3,
      bytes: keep == 50 ? 0 : 18 << 30,
      spaces: [
        GcPreviewRow(id: 'survival', name: 'Survival', now: 132, after: keep, bytes: 12 << 30),
        GcPreviewRow(id: 'creativo', name: 'Creativo', now: 57, after: keep, bytes: 4 << 30),
        GcPreviewRow(
          id: 'avventura',
          name: 'Avventura',
          now: 211,
          after: keep,
          bytes: 2 << 30,
          ownRules: true,
        ),
      ],
    );

    /// Mounts the app and opens the dialog; returns its future outcome.
    Future<({Future<GcReport?> result})> open(
      WidgetTester t, {
      List<int>? asked,
      Future<GcReport> Function(int keep)? run,
    }) async {
      await pumpApp(t, dialogApp());
      final r = showMsDialog<GcReport>(
        context: dialogContext(t),
        builder: (_) => GcDialog(
          preview: (k) async {
            asked?.add(k);
            return preview(k);
          },
          run: run ?? (k) async => GcReport(generations: 400 - k * 3, blobs: 900, bytes: 18 << 30),
        ),
      );
      await settleDialog(t);
      return (result: r);
    }

    testWidgets('preview with the last 20, change to 5, cleanup', (t) async {
      final asked = <int>[];
      final r = (await open(t, asked: asked)).result;
      await settleDialog(t);
      expect(asked, [CleanupKeep.preset]);
      expect(find.textContaining('da 400 a 60'), findsOneWidget);
      expect(find.textContaining('18 GB'), findsWidgets);
      expect(msTextContaining('regole proprie'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('ultime 5').first);
      await settleDialog(t);
      expect(asked, [20, 5]);
      expect(find.textContaining('da 400 a 15'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Pulisci ora').first);
      await settleDialog(t);
      final rep = await r;
      expect(rep!.generations, 385);
      expect(find.byType(GcDialog), findsNothing);
    });

    testWidgets('nothing to remove: Pulisci ora disabled', (t) async {
      await open(t);
      await settleDialog(t);
      await t.tap(find.bySemanticsLabel('ultime 50').first);
      await settleDialog(t);
      expect(find.text('Nessuna versione da eliminare con questa scelta.'), findsOneWidget);
      final run = t.widget<MsButton>(
        find.byWidgetPredicate((w) => w is MsButton && w.label == 'Pulisci ora'),
      );
      expect(run.onPressed, isNull);
    });

    testWidgets('cleanup error: the dialog stays open and says so', (t) async {
      await open(t, run: (_) async => throw const ApiError(ErrorCode.forbidden, 'no'));
      await settleDialog(t);
      await t.tap(find.bySemanticsLabel('Pulisci ora').first);
      await settleDialog(t);
      expect(find.byType(GcDialog), findsOneWidget);
      expect(find.text('Pulizia non riuscita'), findsOneWidget);
    });

    testWidgets('golden', (t) async {
      await dialogGolden(
        t,
        'gc',
        (c) => showMsDialog<GcReport>(
          context: c,
          builder: (_) => GcDialog(
            preview: (k) async => preview(k),
            run: (k) async => const GcReport(generations: 0, blobs: 0, bytes: 0),
          ),
        ),
      );
    });
  });
}
