// Pixel drawing primitives: all rectangles are expressed in design px and
// land on physical pixel boundaries, because the origin is aligned to the
// physical pixel (pixelSnapDelta) and sizes are multiples of the unit.
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'grid.dart';

/// Canvas with design-px coordinates from an already aligned origin.
class PixelCanvas {
  PixelCanvas(this.canvas, this.g, this.origin);

  final Canvas canvas;
  final PixelGrid g;
  final Offset origin;
  final Paint _paint = Paint()..isAntiAlias = true;

  /// New canvas shifted by [dx]/[dy] WHOLE physical pixels.
  PixelCanvas shiftPhys(int dx, int dy) =>
      PixelCanvas(canvas, g, origin + Offset(g.phys(dx), g.phys(dy)));

  /// Filled rectangle in design px.
  void rect(num x, num y, num w, num h, Color color) {
    if (w <= 0 || h <= 0) return;
    _paint.color = color;
    canvas.drawRect(Rect.fromLTWH(origin.dx + g.d(x), origin.dy + g.d(y), g.d(w), g.d(h)), _paint);
  }

  /// Filled rectangle in WHOLE physical pixels (for icons with own scale).
  void rectPhys(int x, int y, int w, int h, Color color) {
    if (w <= 0 || h <= 0) return;
    _paint.color = color;
    canvas.drawRect(
      Rect.fromLTWH(origin.dx + g.phys(x), origin.dy + g.phys(y), g.phys(w), g.phys(h)),
      _paint,
    );
  }

  /// 2 px "pixel" outline with bevelled corners (like --ms-ring): four sides
  /// without the corner squares.
  void ring(num x, num y, num w, num h, Color color, {num t = 2}) {
    rect(x - t, y, t, h, color);
    rect(x + w, y, t, h, color);
    rect(x, y - t, w, t, color);
    rect(x, y + h, w, t, color);
  }

  /// Solid square outline (CSS outline) around the given rectangle.
  void outline(num x, num y, num w, num h, Color color, {num t = 2}) {
    rect(x - t, y - t, w + 2 * t, t, color);
    rect(x - t, y + h, w + 2 * t, t, color);
    rect(x - t, y, t, h, color);
    rect(x + w, y, t, h, color);
  }

  /// Bevel (--ms-bevel-out / -in): light on top+left over shadow on
  /// right+bottom; [inverted] swaps the colours.
  void bevel(num w, num h, Color light, Color shadow, {bool inverted = false}) {
    final a = inverted ? shadow : light; // top + left (above)
    final b = inverted ? light : shadow; // right + bottom
    rect(w - 2, 0, 2, h, b);
    rect(0, h - 2, w, 2, b);
    rect(0, 0, w, 2, a);
    rect(0, 0, 2, h, a);
  }

  void image(ui.Image img, num x, num y, num w, num h) {
    final dst = Rect.fromLTWH(origin.dx + g.d(x), origin.dy + g.d(y), g.d(w), g.d(h));
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      dst,
      Paint()..filterQuality = FilterQuality.none,
    );
  }
}

typedef PixelPainter = void Function(PixelCanvas c, double w, double h);

/// Pixel box with one child: sizes rounded up to the unit, background/borders
/// drawn by [painter] (in design px, on the inner box), [outset] outer zone
/// reserved for outlines and sides that leave the box.
class PixelFrame extends SingleChildRenderObjectWidget {
  const PixelFrame({
    super.key,
    required this.painter,
    this.padding = EdgeInsets.zero,
    this.outset = EdgeInsets.zero,
    this.minWidth = 0,
    this.minHeight = 0,
    this.centerX = false,
    this.centerY = false,
    this.fillHeight = false,
    this.childShiftPhys = 0,
    this.repaintKey,
    super.child,
  });

  final PixelPainter painter;
  final EdgeInsets padding; // design px
  final EdgeInsets outset; // design px
  final double minWidth; // design px (inner box)
  final double minHeight;
  final bool centerX;
  final bool centerY;

  /// With a minimum height imposed by the parent the box fills it entirely,
  /// rounded down to the unit, and the child receives the inner height as
  /// its minimum (or, with [centerY], stays free and is centred). Without
  /// it, the box follows the child as usual.
  final bool fillHeight;
  final int childShiftPhys; // vertical shift of the child, physical pixels
  final Object? repaintKey; // changes => repaint

  @override
  RenderPixelFrame createRenderObject(BuildContext context) => RenderPixelFrame(
    grid: PixelScope.of(context),
    painter: painter,
    padding: padding,
    outset: outset,
    minWidth: minWidth,
    minHeight: minHeight,
    centerX: centerX,
    centerY: centerY,
    fillHeight: fillHeight,
    childShiftPhys: childShiftPhys,
    repaintKey: repaintKey,
  );

  @override
  void updateRenderObject(BuildContext context, RenderPixelFrame renderObject) {
    renderObject
      ..grid = PixelScope.of(context)
      ..painter = painter
      ..padding = padding
      ..outset = outset
      ..minWidth = minWidth
      ..minHeight = minHeight
      ..centerX = centerX
      ..centerY = centerY
      ..fillHeight = fillHeight
      ..childShiftPhys = childShiftPhys
      ..repaintKey = repaintKey;
  }
}

class RenderPixelFrame extends RenderShiftedBox {
  RenderPixelFrame({
    required PixelGrid grid,
    required this.painter,
    required EdgeInsets padding,
    required EdgeInsets outset,
    required double minWidth,
    required double minHeight,
    required bool centerX,
    required bool centerY,
    bool fillHeight = false,
    required int childShiftPhys,
    Object? repaintKey,
  }) : _grid = grid,
       _fillHeight = fillHeight,
       _padding = padding,
       _outset = outset,
       _minWidth = minWidth,
       _minHeight = minHeight,
       _centerX = centerX,
       _centerY = centerY,
       _childShiftPhys = childShiftPhys,
       _repaintKey = repaintKey,
       super(null);

  PixelGrid _grid;
  set grid(PixelGrid v) {
    if (v == _grid) return;
    _grid = v;
    markNeedsLayout();
  }

  // The painter is a closure: it is always replaced, repainting is driven
  // by repaintKey.
  PixelPainter painter;

  EdgeInsets _padding;
  set padding(EdgeInsets v) {
    if (v == _padding) return;
    _padding = v;
    markNeedsLayout();
  }

  EdgeInsets _outset;
  set outset(EdgeInsets v) {
    if (v == _outset) return;
    _outset = v;
    markNeedsLayout();
  }

  double _minWidth;
  set minWidth(double v) {
    if (v == _minWidth) return;
    _minWidth = v;
    markNeedsLayout();
  }

  double _minHeight;
  set minHeight(double v) {
    if (v == _minHeight) return;
    _minHeight = v;
    markNeedsLayout();
  }

  bool _centerX;
  set centerX(bool v) {
    if (v == _centerX) return;
    _centerX = v;
    markNeedsLayout();
  }

  bool _centerY;
  set centerY(bool v) {
    if (v == _centerY) return;
    _centerY = v;
    markNeedsLayout();
  }

  bool _fillHeight;
  set fillHeight(bool v) {
    if (v == _fillHeight) return;
    _fillHeight = v;
    markNeedsLayout();
  }

  int _childShiftPhys;
  set childShiftPhys(int v) {
    if (v == _childShiftPhys) return;
    _childShiftPhys = v;
    markNeedsPaint();
  }

  Object? _repaintKey;
  set repaintKey(Object? v) {
    if (v == _repaintKey) return;
    _repaintKey = v;
    markNeedsPaint();
  }

  Size _box = Size.zero; // inner box, logical

  // Intrinsic measures: child plus padding, rounded up to the unit, with
  // the minimums and the outer zone (needed by Table, IntrinsicWidth and
  // the like).
  double _intrinsicW(double childW) {
    final pad = _l(_padding);
    final out = _l(_outset);
    var w = _grid.ceilToUnit(childW + pad.horizontal);
    if (w < _grid.d(_minWidth)) w = _grid.d(_minWidth);
    return w + out.horizontal;
  }

  double _intrinsicH(double childH) {
    final pad = _l(_padding);
    final out = _l(_outset);
    var h = _grid.ceilToUnit(childH + pad.vertical);
    if (h < _grid.d(_minHeight)) h = _grid.d(_minHeight);
    return h + out.vertical;
  }

  double _innerExtent(double extent, bool horizontal) {
    if (!extent.isFinite) return extent;
    final pad = _l(_padding);
    final out = _l(_outset);
    final v = extent - (horizontal ? pad.horizontal + out.horizontal : pad.vertical + out.vertical);
    return v < 0 ? 0 : v;
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _intrinsicW(child?.getMinIntrinsicWidth(_innerExtent(height, false)) ?? 0);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _intrinsicW(child?.getMaxIntrinsicWidth(_innerExtent(height, false)) ?? 0);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _intrinsicH(child?.getMinIntrinsicHeight(_innerExtent(width, true)) ?? 0);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _intrinsicH(child?.getMaxIntrinsicHeight(_innerExtent(width, true)) ?? 0);

  EdgeInsets _l(EdgeInsets e) =>
      EdgeInsets.fromLTRB(_grid.d(e.left), _grid.d(e.top), _grid.d(e.right), _grid.d(e.bottom));

  @override
  void performLayout() {
    final g = _grid;
    final pad = _l(_padding);
    final out = _l(_outset);
    var inner = constraints.deflate(out).deflate(pad).loosen();
    // imposed minimum height (e.g. an MsEqualRow column): the box fills it,
    // rounded down to the unit. A minimum is used rather than a tight
    // constraint because a child with a tight constraint becomes a
    // relayout boundary and the row would no longer know that the content
    // has grown.
    final fill = _fillHeight && constraints.minHeight > 0 && constraints.minHeight.isFinite;
    final fillH = fill
        ? ((constraints.minHeight - out.vertical) / g.unit + 1e-6).floorToDouble() * g.unit
        : 0.0;
    if (fill && !_centerY) {
      final ih = (fillH - pad.vertical).clamp(0.0, inner.maxHeight);
      inner = inner.copyWith(minHeight: ih);
    }
    Size cs = Size.zero;
    if (child != null) {
      child!.layout(inner, parentUsesSize: true);
      cs = child!.size;
    }
    var bw = g.ceilToUnit(cs.width + pad.horizontal);
    var bh = g.ceilToUnit(cs.height + pad.vertical);
    if (bw < g.d(_minWidth)) bw = g.d(_minWidth);
    if (bh < g.d(_minHeight)) bh = g.d(_minHeight);
    if (fill && bh < fillH) bh = fillH;
    // If the parent imposes a width (e.g. stretch), it is respected,
    // rounded down to the unit.
    final maxW = constraints.maxWidth - out.horizontal;
    if (constraints.hasTightWidth && maxW.isFinite) {
      bw = (maxW / g.unit + 1e-6).floorToDouble() * g.unit;
    }
    _box = Size(bw, bh);
    size = constraints.constrain(Size(bw + out.horizontal, bh + out.vertical));
    if (child != null) {
      var dx = out.left + pad.left;
      var dy = out.top + pad.top;
      if (_centerX) dx = out.left + g.roundToUnit((bw - cs.width) / 2);
      if (_centerY) dy = out.top + g.roundToUnit((bh - cs.height) / 2);
      (child!.parentData! as BoxParentData).offset = Offset(dx, dy);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final g = _grid;
    final base = offset + pixelSnapDelta(this, g);
    final out = _l(_outset);
    final c = PixelCanvas(context.canvas, g, base + out.topLeft);
    painter(c, _box.width / g.unit * 2, _box.height / g.unit * 2);
    if (child != null) {
      final pd = child!.parentData! as BoxParentData;
      context.paintChild(child!, base + pd.offset + Offset(0, g.phys(_childShiftPhys)));
    }
  }

  @override
  bool hitTestSelf(Offset position) => size.contains(position);
}

/// Fixed-size pixel leaf in design px.
class PixelBox extends LeafRenderObjectWidget {
  const PixelBox({
    super.key,
    required this.width,
    required this.height,
    required this.painter,
    this.repaintKey,
  });

  final double width;
  final double height;
  final PixelPainter painter;
  final Object? repaintKey;

  @override
  RenderPixelBox createRenderObject(BuildContext context) =>
      RenderPixelBox(PixelScope.of(context), width, height, painter, repaintKey);

  @override
  void updateRenderObject(BuildContext context, RenderPixelBox renderObject) {
    renderObject.update(PixelScope.of(context), width, height, painter, repaintKey);
  }
}

class RenderPixelBox extends RenderBox {
  RenderPixelBox(this._g, this._w, this._h, this._painter, this._key);

  PixelGrid _g;
  double _w;
  double _h;
  PixelPainter _painter;
  Object? _key;

  void update(PixelGrid g, double w, double h, PixelPainter p, Object? key) {
    final relayout = g != _g || w != _w || h != _h;
    final repaint = key != _key;
    _g = g;
    _w = w;
    _h = h;
    _painter = p;
    _key = key;
    if (relayout) {
      markNeedsLayout();
    } else if (repaint) {
      markNeedsPaint();
    }
  }

  @override
  void performLayout() {
    size = constraints.constrain(Size(_g.d(_w), _g.d(_h)));
  }

  @override
  double computeMinIntrinsicWidth(double height) => _g.d(_w);

  @override
  double computeMaxIntrinsicWidth(double height) => _g.d(_w);

  @override
  double computeMinIntrinsicHeight(double width) => _g.d(_h);

  @override
  double computeMaxIntrinsicHeight(double width) => _g.d(_h);

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = PixelCanvas(context.canvas, _g, offset + pixelSnapDelta(this, _g));
    _painter(c, _w, _h);
  }
}

/// Empty space in design px.
class PixelGap extends StatelessWidget {
  const PixelGap(this.w, [this.h, Key? key]) : super(key: key);
  final double w;
  final double? h;
  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return SizedBox(width: g.d(w), height: g.d(h ?? w));
  }
}
