// History of a server: list with filter and search, detail with the
// differences, restore only for admins and with confirmation.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/screens/history/generation_row.dart';
import 'package:minesync_desktop/src/screens/lazy_rows.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:minesync_desktop/src/state/space_types.dart';
import 'package:ms_protocol/ms_protocol.dart' show GenerationKind;
import 'package:ms_ui/ms_ui.dart';

import 'home_test.dart' show homeSpaces;
import 'support/app_harness.dart';
import 'support/finders.dart';
import 'support/rebuilds.dart';

const _diff56 = GenerationDiff(
  parent: 55,
  added: [('world/region/r.1.0.mca', 9800 << 10), ('world/data/map_3.dat', 4 << 10)],
  changed: [
    ('world/region/r.0.0.mca', 7 << 20),
    ('world/region/r.-1.0.mca', 6 << 20),
    ('world/level.dat', 4 << 10),
    ('world/playerdata/a1.dat', 12 << 10),
    ('world/stats/a1.json', 3 << 10),
    ('world/region/r.2.3.mca', 2 << 20),
    ('world/region/r.0.-1.mca', 7 << 20),
    ('world/advancements/a1.json', 2 << 10),
    ('world/data/raids.dat', 1 << 10),
  ],
  removed: [('world/data/old.dat', 1 << 10)],
);

AppState historyState({bool admin = true}) => testState(
  setup: (s) {
    s.debugSet(
      spaces: homeSpaces(),
      hub: sampleHub(admin: admin),
      route: const HistoryRoute('creativo'),
    );
    s
        .spaceState('creativo')
        .debugSet(
          history: [
            sampleGen(57, author: 'carol'),
            sampleGen(56),
            sampleGen(55, author: 'carol'),
            sampleGen(54, author: 'alice'),
          ],
          historyEnd: false,
          diffs: {
            56: _diff56,
            57: const GenerationDiff(
              parent: 56,
              added: [],
              changed: [('world/level.dat', 4 << 10)],
              removed: [],
            ),
          },
        );
  },
);

void main() {
  setUpAll(loadFonts);

  testWidgets('the newest version is selected; arrows and clicks change version', (t) async {
    await pumpApp(t, historyState());
    expect(msText('Storia di Creativo'), findsOneWidget);
    expect(msText('Differenze con la #56'), findsNothing);
    // the current version does not offer restore
    expect(msButton('Ripristina #57…'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(msButton('Ripristina #56…'), findsOneWidget);
    expect(msText('world/region/r.0.0.mca'), findsOneWidget);
    // up to 12 files the list is complete, without «and N more files»
    expect(msTextContaining('e altri'), findsNothing);
    // the file filter is a segmented selector
    final dynamic seg = t.widget(
      find.byWidgetPredicate(
        (w) => w is MsSegmented && w.segments.first.label.startsWith('Aggiunti'),
      ),
    );
    seg.onChanged(seg.segments.first.value);
    await t.pump();
    expect(msText('world/region/r.1.0.mca'), findsOneWidget);
  });

  test('history behind the head: it must be re-read', () {
    final s = historyState();
    final ss = s.spaceState('creativo');
    expect(ss.historyBehind(57), isFalse);
    // a save that arrived while the page was closed
    expect(ss.historyBehind(58), isTrue);
    expect(ss.historyBehind(null), isFalse);
    ss.debugSet(history: const []);
    expect(ss.historyBehind(58), isFalse, reason: 'empty: initState loads it');
  });

  testWidgets('search by author', (t) async {
    await pumpApp(t, historyState());
    await t.enterText(find.byType(EditableText), 'alice');
    await t.pump();
    expect(msButton('Ripristina #54…'), findsOneWidget);
  });

  testWidgets('search by number; automatic saves are saves', (t) async {
    final s = historyState();
    s
        .spaceState('creativo')
        .debugSet(
          history: [
            sampleGen(57, kind: GenerationKind.restore),
            sampleGen(56, kind: GenerationKind.autosave),
            sampleGen(55),
          ],
        );
    Finder row(int n) => find.descendant(
      of: find.byType(GenerationRow),
      matching: find.byWidgetPredicate((w) => w is MsLevel && w.text == '#$n'),
    );
    await pumpApp(t, s);
    await t.enterText(find.byType(EditableText), '#56');
    await t.pump();
    expect(row(56), findsOneWidget);
    expect(row(55), findsNothing);
    await t.enterText(find.byType(EditableText), '');
    await t.pump();
    await t.tap(find.bySemanticsLabel('Salvataggi'));
    await t.pump();
    expect(row(57), findsNothing);
    expect(row(56), findsOneWidget);
    expect(row(55), findsOneWidget);
  });

  testWidgets('restore: the head cannot be restored, the others ask for confirmation', (t) async {
    await pumpApp(t, historyState());
    expect(msButton('Ripristina #57…'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.tap(msButton('Ripristina #56…'));
    await t.pump(const Duration(seconds: 1));
    expect(msText('Ripristinare la #56?'), findsOneWidget);
    expect(msButton('Ripristina come #58'), findsOneWidget);
    await t.tap(msButton('Annulla'));
    await t.pump(const Duration(seconds: 1));
    expect(msText('Ripristinare la #56?'), findsNothing);
  });

  testWidgets('non-admins cannot restore', (t) async {
    await pumpApp(t, historyState(admin: false));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(msButton('Ripristina #56…'), findsNothing);
  });

  // side-by-side or short windows: the History column is narrow and the
  // scrollbar shows up; filter and tabs must not overflow the edges
  for (final size in const [Size(934, 680), Size(1280, 680), Size(934, 1360)]) {
    testWidgets('history at ${size.width.toInt()}×${size.height.toInt()}: no layout errors', (
      t,
    ) async {
      await pumpApp(t, historyState(), size: size);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('history: golden', (t) async {
    final s = historyState();
    await pumpApp(t, s);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await expectAppGolden(t, 'history', s, size: const Size(1280, 1180));
  });

  testWidgets('restore confirmation: golden', (t) async {
    final s = historyState();
    await pumpApp(t, s);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.tap(msButton('Ripristina #56…'));
    await t.pump(const Duration(seconds: 1));
    await expectAppGolden(t, 'history_restore', s, size: const Size(1280, 1180), dprs: [1.0]);
  });

  testWidgets('history of 500 versions, with 300 files in one', (t) async {
    final s = historyState();
    s
        .spaceState('creativo')
        .debugSet(
          history: [for (var n = 500; n > 0; n--) sampleGen(n)],
          historyEnd: true,
          diffs: {
            500: GenerationDiff(
              parent: 499,
              added: const [],
              changed: [for (var i = 0; i < 400; i++) ('world/f$i.dat', 1 << 10)],
              removed: const [],
            ),
          },
        );
    await pumpApp(t, s);
    await t.pump();
    final rows = find.byType(GenerationRow, skipOffstage: false);
    expect(rows, findsNWidgets(LazyRows.step));
    Finder file(int i) => msText('world/f$i.dat');
    expect(file(0), findsOneWidget);
    expect(file(LazyRows.step), findsNothing);

    await scrollToEnd(t, rows);
    expect(rows, findsNWidgets(500));
    await scrollToEnd(t, file(0));
    expect(file(299), findsOneWidget);
    expect(msTextContaining('e altri 100'), findsOneWidget);
  });
}
