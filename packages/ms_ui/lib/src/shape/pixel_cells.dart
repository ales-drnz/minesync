// Drawings in cells: icons, tiles, faces, landscapes and the logo.
import 'package:flutter/widgets.dart';

import 'pixel_grid.dart';
import 'stepped_border.dart';

/// A drawing in cells: runs `x, y, length, colour` where the colour is an
/// index in the list given to [PixelCells].
@immutable
final class MsCellArt {
  const MsCellArt(this.width, this.height, this.runs);

  /// The art of [rows] of colour indices; -1 is an empty cell.
  factory MsCellArt.fromRows(List<List<int>> rows) {
    final out = <int>[];
    for (var y = 0; y < rows.length; y++) {
      final r = rows[y];
      for (var x = 0; x < r.length;) {
        final c = r[x];
        var end = x + 1;
        while (end < r.length && r[end] == c) {
          end++;
        }
        if (c >= 0) out.addAll([x, y, end - x, c]);
        x = end;
      }
    }
    return MsCellArt(rows.isEmpty ? 0 : rows.first.length, rows.length, out);
  }

  final int width;
  final int height;
  final List<int> runs;
}

/// Paints [art] with cells of [cell] dp, each a whole number of physical
/// pixels, from the nearest physical pixel. [corners] cuts it with the stepped
/// shape. It is decorative: name it with a `Semantics` where it says something.
class PixelCells extends StatelessWidget {
  const PixelCells(
    this.art, {
    super.key,
    required this.cell,
    required this.colors,
    this.corners = MsCorners.none,
  });

  final MsCellArt art;
  final double cell;
  final List<Color> colors;
  final MsCorners corners;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return _Cells(art: art, px: g.px(cell), colors: colors, corners: corners, grid: g);
  }
}

class _Cells extends LeafRenderObjectWidget {
  const _Cells({
    required this.art,
    required this.px,
    required this.colors,
    required this.corners,
    required this.grid,
  });

  final MsCellArt art;
  final int px;
  final List<Color> colors;
  final MsCorners corners;
  final PixelGrid grid;

  @override
  _RenderCells createRenderObject(BuildContext context) => _RenderCells(this);

  @override
  void updateRenderObject(BuildContext context, _RenderCells renderObject) =>
      renderObject._update(this);
}

class _RenderCells extends RenderBox {
  _RenderCells(this._w);

  _Cells _w;

  void _update(_Cells w) {
    final old = _w;
    _w = w;
    if (old.px != w.px ||
        old.grid != w.grid ||
        old.art.width != w.art.width ||
        old.art.height != w.art.height) {
      markNeedsLayout();
    } else if (!identical(old.art, w.art) ||
        old.corners != w.corners ||
        !_same(old.colors, w.colors)) {
      markNeedsPaint();
    }
  }

  static bool _same(List<Color> a, List<Color> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Size get _full => Size(_w.grid.phys(_w.art.width * _w.px), _w.grid.phys(_w.art.height * _w.px));

  @override
  void performLayout() => size = constraints.constrain(_full);

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(_full);

  @override
  double computeMinIntrinsicWidth(double height) => _full.width;

  @override
  double computeMaxIntrinsicWidth(double height) => _full.width;

  @override
  double computeMinIntrinsicHeight(double width) => _full.height;

  @override
  double computeMaxIntrinsicHeight(double width) => _full.height;

  @override
  void paint(PaintingContext context, Offset offset) {
    final g = _w.grid;
    // centred when the parent gives another size, on a whole physical pixel
    final wanted =
        offset + Offset((size.width - _full.width) / 2, (size.height - _full.height) / 2);
    final global = localToGlobal(wanted - offset);
    final at = wanted + Offset(g.snap(global.dx) - global.dx, g.snap(global.dy) - global.dy);
    final canvas = context.canvas;
    final clip = _w.corners != MsCorners.none;
    if (clip) {
      final delta = localToGlobal(Offset.zero) - offset;
      canvas
        ..save()
        ..clipPath(
          SteppedBorder.corners(
            _w.corners,
            grid: g,
          ).getOuterPath((at & _full).shift(delta)).shift(-delta),
          doAntiAlias: false,
        );
    }
    final c = g.phys(_w.px);
    final r = _w.art.runs;
    final paint = Paint()..isAntiAlias = false;
    for (var i = 0; i < r.length; i += 4) {
      paint.color = _w.colors[r[i + 3]];
      canvas.drawRect(
        Rect.fromLTWH(at.dx + r[i] * c, at.dy + r[i + 1] * c, r[i + 2] * c, c),
        paint,
      );
    }
    if (clip) canvas.restore();
  }
}
