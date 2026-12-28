// The stepped corner: a staircase of whole cells.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'pixel_grid.dart';

/// The four corners of a surface, in cells of 4 dp.
@immutable
final class MsCorners {
  const MsCorners(this.tl, this.tr, this.br, this.bl);

  /// The same staircase on the four corners.
  const MsCorners.all(int k) : this(k, k, k, k);

  /// [start] at the left, [end] at the right: the pieces of a horizontal group.
  const MsCorners.horizontal({int start = 0, int end = 0}) : this(start, end, end, start);

  /// [top] and [bottom]: the pieces of a vertical group.
  const MsCorners.vertical({int top = 0, int bottom = 0}) : this(top, top, bottom, bottom);

  /// Plain edges.
  static const none = MsCorners.all(0);

  final int tl;
  final int tr;
  final int br;
  final int bl;

  /// Every corner [by] cells larger.
  MsCorners grow(int by) => MsCorners(tl + by, tr + by, br + by, bl + by);

  @override
  bool operator ==(Object other) =>
      other is MsCorners && other.tl == tl && other.tr == tr && other.br == br && other.bl == bl;

  @override
  int get hashCode => Object.hash(tl, tr, br, bl);

  @override
  String toString() => 'MsCorners($tl, $tr, $br, $bl)';
}

/// Insets in cells, row by row from the edge, for corners of 0 to 7 cells.
const List<List<int>> msStepRows = [
  [],
  [1],
  [2, 1],
  [3, 1, 1],
  [4, 2, 1, 1],
  [5, 3, 2, 1, 1],
  [6, 4, 2, 2, 1, 1],
  [7, 5, 3, 2, 2, 1, 1],
];

/// The shape of every surface: corners cut in whole cells, plain sides.
///
/// The four edges of the rectangle are rounded to physical pixels before the
/// path is built, and a corner never exceeds half of the shorter side. Paint
/// the path with `isAntiAlias: false`. `MsSurface` does all of it, with the
/// springs and the focus shape; use this class for a clip or a custom painter.
@immutable
class SteppedBorder extends ShapeBorder {
  const SteppedBorder(this.tl, this.tr, this.br, this.bl, {required this.grid});

  SteppedBorder.corners(MsCorners c, {required this.grid})
    : tl = c.tl,
      tr = c.tr,
      br = c.br,
      bl = c.bl;

  final int tl;
  final int tr;
  final int br;
  final int bl;
  final PixelGrid grid;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  /// [rect] with its edges on whole physical pixels.
  Rect snap(Rect rect) => Rect.fromLTRB(
    grid.snap(rect.left),
    grid.snap(rect.top),
    grid.snap(rect.right),
    grid.snap(rect.bottom),
  );

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final r = snap(rect);
    final u = grid.unit;
    final most = math.max(0, (math.min(r.width, r.height) / 2 / u + 1e-6).floor());
    List<int> rows(int k) => msStepRows[k.clamp(0, math.min(most, msStepRows.length - 1))];
    final path = Path();
    var first = true;
    void to(double x, double y) {
      if (first) {
        path.moveTo(x, y);
        first = false;
      } else {
        path.lineTo(x, y);
      }
    }

    // each corner from one side to the next; [sx] and [sy] point inwards
    void corner(List<int> rows, double x, double y, int sx, int sy, {required bool fromSide}) {
      final points = <(double, double)>[];
      if (rows.isEmpty) {
        points.add((x, y));
      } else {
        // from the horizontal edge down to the vertical one
        for (var i = 0; i < rows.length; i++) {
          final inset = x + sx * rows[i] * u;
          points
            ..add((inset, y + sy * i * u))
            ..add((inset, y + sy * (i + 1) * u));
        }
        points.add((x, y + sy * rows.length * u));
      }
      for (final (px, py) in fromSide ? points.reversed : points) {
        to(px, py);
      }
    }

    corner(rows(tl), r.left, r.top, 1, 1, fromSide: true);
    corner(rows(tr), r.right, r.top, -1, 1, fromSide: false);
    corner(rows(br), r.right, r.bottom, -1, -1, fromSide: true);
    corner(rows(bl), r.left, r.bottom, 1, -1, fromSide: false);
    return path..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  /// The cells are fixed by the grid: scaling the shape changes nothing.
  @override
  ShapeBorder scale(double t) => this;

  /// Between two shapes the corners go through whole cells only.
  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is SteppedBorder ? _lerp(a, this, t) : null;

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is SteppedBorder ? _lerp(this, b, t) : null;

  static SteppedBorder _lerp(SteppedBorder a, SteppedBorder b, double t) {
    int at(int x, int y) => math.max(0, (x + (y - x) * t).round());
    return SteppedBorder(
      at(a.tl, b.tl),
      at(a.tr, b.tr),
      at(a.br, b.br),
      at(a.bl, b.bl),
      grid: b.grid,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SteppedBorder &&
      other.tl == tl &&
      other.tr == tr &&
      other.br == br &&
      other.bl == bl &&
      other.grid == grid;

  @override
  int get hashCode => Object.hash(tl, tr, br, bl, grid);

  @override
  String toString() => 'SteppedBorder($tl, $tr, $br, $bl)';
}
