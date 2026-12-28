// The steps of the corners: whole cells on whole physical pixels, at every
// scale the design is checked on.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

import '../support/golden.dart';

const _bg = Color(0xff121712);
const _ink = Color(0xffe2e6da);
const _fill = Color(0xff8bd45f);

/// Empty cells of each row of a corner of [k] cells, from the outside: the
/// same steps for every size.
List<int> _rows(Pixels p, int cell, {int x0 = 0, int y0 = 0, int rows = 8}) => [
  for (var r = 0; r < rows; r++)
    () {
      var x = 0;
      while (p.at(x0 + x, y0 + r * cell) == _bg.toARGB32()) {
        x++;
      }
      expect(x % cell, 0, reason: 'row $r starts between two cells');
      return x ~/ cell;
    }(),
];

void main() {
  test('one cell is 4 dp in whole physical pixels', () {
    expect([for (final d in dprs) PixelGrid.forDpr(d).cell], [4, 5, 6, 7, 8]);
    expect([for (final d in dprs) PixelGrid.forDpr(d).px(2)], [2, 3, 3, 4, 4]);
    expect([for (final d in dprs) PixelGrid.forDpr(d).px(3)], [3, 4, 5, 5, 6]);
    expect(PixelGrid.forDpr(1, step: 1).scale, 1.25);
  });

  for (final dpr in dprs) {
    testWidgets('corners, colours and position at $dpr', (t) async {
      setView(t, dpr: dpr);
      final g = PixelGrid.forDpr(dpr);
      for (final k in [0, 1, 2, 3, 4, 5, 6]) {
        await t.pumpWidget(
          host(
            dpr: dpr,
            ColoredBox(
              color: _bg,
              // a place that is not on a physical pixel
              child: Padding(
                padding: const EdgeInsets.only(left: 16.3, top: 16.4, right: 24, bottom: 24),
                child: MsSurface(
                  key: ValueKey(k), // a new surface: nothing springs
                  corners: MsCorners.all(k),
                  color: _fill,
                  child: SizedBox(width: g.d(96), height: g.d(64)),
                ),
              ),
            ),
          ),
        );
        final box = t.renderObject<RenderBox>(find.byType(MsSurface));
        final at = box.localToGlobal(Offset.zero);
        final p = await pixels(t);
        // the capture starts at the top left of the window
        final x0 = (at.dx * dpr).round(), y0 = (at.dy * dpr).round();
        expect(p.colors.difference({_bg.toARGB32()}), {
          _fill.toARGB32(),
        }, reason: 'no half tones, corner $k');
        expect(_rows(p, g.cell, x0: x0, y0: y0), [
          ...msStepRows[k],
          for (var i = msStepRows[k].length; i < 8; i++) 0,
        ]);
      }
    });

    testWidgets('focus shape at $dpr: 4 dp all round, one cell larger', (t) async {
      setView(t, dpr: dpr);
      final g = PixelGrid.forDpr(dpr);
      await t.pumpWidget(
        host(
          dpr: dpr,
          ColoredBox(
            color: _bg,
            child: Padding(
              padding: EdgeInsets.all(g.d(16)),
              child: MsSurface(
                corners: const MsCorners.all(2),
                color: _fill,
                focused: true,
                focusColor: _ink,
                child: SizedBox(width: g.d(80), height: g.d(40)),
              ),
            ),
          ),
        ),
      );
      final p = await pixels(t);
      final at = t.renderObject<RenderBox>(find.byType(MsSurface)).localToGlobal(Offset.zero) * dpr;
      final x = at.dx.round(), y = at.dy.round() + g.px(20);
      // half way down: background, 4 dp of ink, fill
      expect(p.at(x - g.cell - 1, y), _bg.toARGB32());
      for (var i = 1; i <= g.cell; i++) {
        expect(p.at(x - i, y), _ink.toARGB32());
      }
      expect(p.at(x, y), _fill.toARGB32());
      expect(_rows(p, g.cell, x0: x - g.cell, y0: at.dy.round() - g.cell, rows: 5), [
        ...msStepRows[3],
        for (var i = msStepRows[3].length; i < 5; i++) 0,
      ]);
      expect(p.colors, {_bg.toARGB32(), _ink.toARGB32(), _fill.toARGB32()});
    });

    testWidgets('a spring moves by whole cells at $dpr', (t) async {
      setView(t, dpr: dpr);
      Widget at(int k) => MediaQuery(
        data: MediaQueryData(devicePixelRatio: dpr),
        child: MsTheme(
          data: const MsThemeData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: MsSurface(
              corners: MsCorners.all(k),
              color: _fill,
              child: const SizedBox(width: 100, height: 60),
            ),
          ),
        ),
      );
      await t.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: at(1)));
      await t.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: at(5)));
      final seen = <int>{};
      for (var i = 0; i < 60; i++) {
        await t.pump(const Duration(milliseconds: 16));
        seen.add(t.renderObject<RenderMsSurface>(find.byType(MsSurface).first).corners.tl);
      }
      expect(seen, containsAll([2, 3, 4, 5]));
      await t.pumpAndSettle();
      expect(t.renderObject<RenderMsSurface>(find.byType(MsSurface).first).corners.tl, 5);
      expect(t.binding.hasScheduledFrame, isFalse);
    });
  }

  test('SteppedBorder as a ShapeBorder: lerp by whole cells, asymmetric corners', () {
    final g = PixelGrid.forDpr(1);
    final a = SteppedBorder.corners(MsCorners.none, grid: g);
    final b = SteppedBorder.corners(const MsCorners(4, 0, 0, 0), grid: g);
    final half = ShapeBorder.lerp(a, b, .5)! as SteppedBorder;
    expect(half.tl, 2);
    final path = b.getOuterPath(const Rect.fromLTWH(0, 0, 80, 40));
    expect(path.contains(const Offset(1, 1)), isFalse);
    expect(path.contains(const Offset(79, 1)), isTrue);
    expect(path.contains(const Offset(1, 39)), isTrue);
  });
}
