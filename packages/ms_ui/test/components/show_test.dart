// What shows something: rows, slabs, progress, steps, console and pictures,
// and the layouts.
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_ui/src/shape/drawings.dart';
import 'package:ms_ui/src/shape/pixel_cells.dart';

import '../support/golden.dart';

String _position(int at, int of) => 'Step $at of $of';

/// The colour index of each cell, row by row.
String _rowsOf(MsCellArt art) {
  final rows = List.generate(art.height, (_) => List.filled(art.width, '-'));
  for (var i = 0; i < art.runs.length; i += 4) {
    final [x, y, length, c] = art.runs.sublist(i, i + 4);
    rows[y].fillRange(x, x + length, '$c');
  }
  return [for (final r in rows) r.join()].join(' ');
}

void main() {
  setUpAll(loadMsFonts);

  testWidgets('slab: one link plus its action', (t) async {
    final got = <String>[];
    await show(
      t,
      SizedBox(
        width: 600,
        child: Builder(
          builder: (context) => MsSlab(
            colors: MsSlabColors.of(MsTheme.colorsOf(context), MsTone.play),
            semanticLabel: 'Survival',
            onPressed: () => got.add('open'),
            child: Row(
              children: [
                const Expanded(child: MsText('Survival')),
                MsButton(label: 'Copy address', onPressed: () => got.add('copy')),
              ],
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Copy address'));
    expect(got, ['copy'], reason: 'the action does not open the slab too');
    await t.tapAt(t.getTopLeft(find.byType(MsSlab)) + const Offset(200, 24));
    expect(got, ['copy', 'open']);
    // two stops: the slab, then its action
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(got.skip(2), ['open', 'copy']);
  });

  testWidgets('list: only the outer corners of rows at rest, lazy when built', (t) async {
    await show(
      t,
      SizedBox(
        width: 400,
        child: MsList(
          children: [
            for (final n in ['a', 'b', 'c']) MsListRow(title: n),
          ],
        ),
      ),
    );
    final corners = [
      for (final n in ['a', 'b', 'c'])
        t
            .renderObject<RenderMsSurface>(
              find.ancestor(of: find.text(n), matching: find.byType(MsSurface)).first,
            )
            .corners,
    ];
    expect(corners, const [MsCorners(3, 3, 0, 0), MsCorners.none, MsCorners(0, 0, 3, 3)]);

    var built = 0;
    await show(
      t,
      SizedBox(
        width: 400,
        height: 600,
        child: MsList.builder(
          itemCount: 5000,
          itemBuilder: (_, i) {
            built++;
            return MsListRow(title: 'Mod $i');
          },
        ),
      ),
    );
    expect(built, lessThan(40));
  });

  testWidgets('list row: pressed, chosen, off', (t) async {
    var n = 0;
    await show(
      t,
      SizedBox(
        width: 400,
        child: MsList(
          children: [
            MsListRow(title: 'Create', selected: true, onPressed: () => n++),
            MsListRow(title: 'Jade', enabled: false, onPressed: () => n++),
          ],
        ),
      ),
    );
    await t.tap(find.text('Create'));
    // a mod that is off still opens its detail
    await t.tap(find.text('Jade'));
    expect(n, 2);
    expect(t.getSemantics(find.text('Create')), isSemantics(isButton: true, isSelected: true));
  });

  testWidgets('setting row: the control goes below when there is no room', (t) async {
    Future<(Rect, Rect)> at(double width) async {
      await show(
        t,
        SizedBox(
          width: width,
          child: MsList(
            children: [
              MsSettingRow(
                title: 'Default memory',
                description: 'The memory a new server starts with.',
                control: MsButton(label: 'Change the memory', onPressed: () {}),
              ),
            ],
          ),
        ),
      );
      return (t.getRect(find.text('Default memory')), t.getRect(find.byType(MsButton)));
    }

    final (wideText, wide) = await at(700);
    expect(wide.left, greaterThan(wideText.right));
    final (narrowText, narrow) = await at(320);
    expect(narrow.top, greaterThan(narrowText.bottom));
  });

  testWidgets('progress and steps say where they are', (t) async {
    await show(
      t,
      const SizedBox(
        width: 700,
        child: Column(
          children: [
            MsProgress(value: .63, label: 'Downloading updates'),
            MsSteps(
              steps: [MsStep('Update'), MsStep('Playing'), MsStep('Stop')],
              current: 1,
              semanticLabel: 'Steps',
              positionLabel: _position,
            ),
          ],
        ),
      ),
    );
    expect(find.semantics.byPredicate((n) => n.getSemanticsData().value.contains('63')), findsOne);
    expect(
      find.semantics.byPredicate(
        (n) => '${n.getSemanticsData().label}${n.getSemanticsData().value}'.contains('Step 2 of 3'),
      ),
      findsAtLeast(1),
    );
  });

  testWidgets('steps: every name, or only the current one, never cut', (t) async {
    Future<void> steps(double textScale) => show(
      t,
      const SizedBox(
        width: 520,
        child: MsSteps(
          steps: [MsStep('Update'), MsStep('Start'), MsStep('Playing'), MsStep('Stop')],
          current: 2,
          semanticLabel: 'Steps',
        ),
      ),
      textScale: textScale,
    );
    await steps(1);
    for (final name in ['Update', 'Start', 'Playing', 'Stop']) {
      expect(find.text(name), findsOneWidget);
    }
    await steps(2);
    expect(find.text('Playing'), findsOneWidget);
    expect(find.text('Update'), findsNothing);
    expect(find.text('Stop'), findsNothing);
  });

  testWidgets('facts: a long name goes above its value', (t) async {
    Future<bool> beside(double width) async {
      await show(t, SizedBox(width: width, child: const MsFacts([MsFact('Last save', '#129')])));
      return t.getTopLeft(find.text('Last save')).dy == t.getTopLeft(find.text('#129')).dy;
    }

    expect(await beside(400), isTrue);
    expect(await beside(260), isFalse);
  });

  testWidgets('facts: no word breaks in two, also with large text', (t) async {
    const facts = MsFacts([MsFact('Mode', 'Creativo'), MsFact('World', 'Sopravvivenza estrema')]);
    for (final scale in [1.0, 2.0]) {
      for (var width = 120.0; width <= 560; width += 40) {
        await show(
          t,
          SizedBox(width: width, child: facts),
          textScale: scale,
        );
        expect(t.takeException(), isNull);
        for (final p in t.renderObjectList<RenderParagraph>(find.byType(RichText))) {
          expect(
            p.getMinIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(p.constraints.maxWidth),
            reason: '"${p.text.toPlainText()}" in $width at $scale',
          );
        }
      }
    }
  });

  testWidgets('console: follows the end, stops when read, builds only what shows', (t) async {
    List<MsConsoleLine> lines(int n) => [for (var i = 0; i < n; i++) MsConsoleLine('line $i')];
    Widget console(int n) => SizedBox(
      width: 600,
      height: 300,
      child: MsConsole(lines: lines(n), semanticLabel: 'Console', liveLabel: (_) => 'Go to end'),
    );
    await show(t, console(2000));
    await t.pumpAndSettle();
    expect(find.textContaining('line 1999', findRichText: true), findsOneWidget);
    expect(find.textContaining('line ', findRichText: true).evaluate().length, lessThan(60));
    await t.drag(find.byType(MsConsole), const Offset(0, 400));
    await t.pumpAndSettle();
    await show(t, console(2001));
    await t.pumpAndSettle();
    expect(find.textContaining('line 2000', findRichText: true), findsNothing);
    await t.tap(find.text('Go to end'));
    await t.pumpAndSettle();
    expect(find.textContaining('line 2000', findRichText: true), findsOneWidget);
  });

  test('tiles are the drawings of the prototype', () {
    // from parts.js of the design, run apart
    const drawn = {
      'survival': '00000000 00000110 00000000 00000000 00000022 22000233 33222333 44444444',
      'coast': '00000000 01100000 00000000 00000000 20002002 32223223 33333333 44444444',
      'vanilla-2': '00000000 00000110 00000000 00000000 00000000 20220000 32332222 44444444',
    };
    expect(msHash('survival'), 4077737647);
    expect(msHash('coast'), 378429893);
    expect(msHash('vanilla-2'), 2362290383);
    for (final MapEntry(:key, :value) in drawn.entries) {
      expect(_rowsOf(msTileArt(key).$1), value, reason: key);
    }
  });

  testWidgets('avatar: its name is said once, a decorative one is not', (t) async {
    await show(t, const Row(children: [MsAvatar('alice'), MsAvatar('bob', decorative: true)]));
    expect(find.bySemanticsLabel('alice'), findsOneWidget);
    expect(find.bySemanticsLabel('bob'), findsNothing);
  });

  testWidgets('columns: side by side, then one above the other', (t) async {
    Future<(Rect, Rect)> at(double width) async {
      await show(
        t,
        SizedBox(
          width: width,
          child: const MsColumns(
            children: [
              (2, SizedBox(key: Key('a'), height: 20)),
              (1, SizedBox(key: Key('b'), height: 20)),
            ],
          ),
        ),
      );
      return (t.getRect(find.byKey(const Key('a'))), t.getRect(find.byKey(const Key('b'))));
    }

    final (a, b) = await at(1180);
    expect(a.top, b.top);
    expect(a.width, closeTo(b.width * 2, 2));
    final (c, d) = await at(500);
    expect(d.top, greaterThan(c.bottom));
    expect(c.width, 500);
  });

  testWidgets('sectioned page: a side list, a select on a phone', (t) async {
    for (final width in [1100.0, 390.0]) {
      var got = 0;
      await show(
        t,
        SizedBox(
          width: width,
          height: 700,
          child: MsSectionedPage<int>(
            semanticLabel: 'Sections',
            value: 0,
            onChanged: (i) => got = i,
            sections: const [
              MsPageSection(value: 0, label: 'General', icon: MsIcons.gear),
              MsPageSection(value: 1, label: 'Backups', icon: MsIcons.save),
            ],
            child: const MsText('Content'),
          ),
        ),
        size: Size(width + 16, 720),
      );
      expect(find.byType(MsNavItem), width > 900 ? findsNWidgets(2) : findsNothing);
      if (width < 900) {
        await t.tap(find.text('General').first);
        await t.pumpAndSettle();
      }
      await t.tap(find.text('Backups'));
      await t.pumpAndSettle();
      expect(got, 1);
    }
  });

  test('percentage: whole, never 100 before the end', () {
    for (var i = 0; i <= 100; i++) {
      expect(wholePercent(i / 100), i);
    }
    expect(wholePercent(.996), 99);
    expect(wholePercent(1 - 1e-13), 99);
  });
}
