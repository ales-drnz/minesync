// Columns side by side, all as tall as the tallest.
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../shape/pixel_grid.dart';

/// Row of side-by-side columns with one weight each and all as tall as the
/// tallest.
///
/// Each child is measured twice, free in height and then with the height of the
/// tallest as its minimum: no intrinsic sizes, which a `LayoutBuilder` inside
/// could not answer. An `MsStack(fillLast: true)` stretches its last element.
class MsEqualRow extends StatelessWidget {
  const MsEqualRow({super.key, required this.children, this.flex, this.gap = 8});

  final List<Widget> children;

  /// Column weights (default: all 1).
  final List<int>? flex;

  /// Distance between columns in dp (the 8 between panes).
  final double gap;

  @override
  Widget build(BuildContext context) {
    assert(flex == null || flex!.length == children.length, 'one weight per column');
    final g = PixelScope.of(context);
    return _EqualRow(
      flex: flex ?? List.filled(children.length, 1),
      gap: g.d(gap),
      dpr: g.dpr,
      children: children,
    );
  }
}

class _EqualRow extends MultiChildRenderObjectWidget {
  const _EqualRow({required this.flex, required this.gap, required this.dpr, super.children});

  final List<int> flex;
  final double gap;
  final double dpr;

  @override
  _RenderEqualRow createRenderObject(BuildContext context) =>
      _RenderEqualRow(flex: flex, gap: gap, dpr: dpr);

  @override
  void updateRenderObject(BuildContext context, _RenderEqualRow renderObject) {
    renderObject
      ..flex = flex
      ..gap = gap
      ..dpr = dpr;
  }
}

class _BlockParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderEqualRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _BlockParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _BlockParentData> {
  _RenderEqualRow({required List<int> flex, required double gap, required double dpr})
    : _flex = flex,
      _gap = gap,
      _dpr = dpr;

  List<int> _flex;
  set flex(List<int> v) {
    if (listEquals(v, _flex)) return;
    _flex = v;
    markNeedsLayout();
  }

  double _gap;
  set gap(double v) {
    if (v == _gap) return;
    _gap = v;
    markNeedsLayout();
  }

  double _dpr;
  set dpr(double v) {
    if (v == _dpr) return;
    _dpr = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _BlockParentData) child.parentData = _BlockParentData();
  }

  List<RenderBox> get _kids {
    final out = <RenderBox>[];
    var c = firstChild;
    while (c != null) {
      out.add(c);
      c = childAfter(c);
    }
    return out;
  }

  int _flexAt(int i) => i < _flex.length ? math.max(1, _flex[i]) : 1;

  // Column widths, rounded down to the physical pixel.
  List<double> _widths(double maxWidth, int n) {
    if (n == 0) return const [];
    final total = [for (var i = 0; i < n; i++) _flexAt(i)].fold(0, (a, b) => a + b);
    final free = math.max(0.0, maxWidth - _gap * (n - 1));
    return [
      for (var i = 0; i < n; i++) (free * _flexAt(i) / total * _dpr + 1e-6).floorToDouble() / _dpr,
    ];
  }

  Size _layout(BoxConstraints constraints, {required bool dry}) {
    final kids = _kids;
    if (kids.isEmpty) return constraints.smallest;
    assert(constraints.hasBoundedWidth, 'MsEqualRow needs a bounded width');
    final ws = _widths(constraints.maxWidth, kids.length);
    var h = constraints.minHeight;
    final sizes = <Size>[];
    for (var i = 0; i < kids.length; i++) {
      final cc = BoxConstraints(minWidth: ws[i], maxWidth: ws[i], maxHeight: constraints.maxHeight);
      final s = dry ? kids[i].getDryLayout(cc) : _lay(kids[i], cc);
      sizes.add(s);
      h = math.max(h, s.height);
    }
    if (!dry) {
      var x = 0.0;
      for (var i = 0; i < kids.length; i++) {
        // height as a minimum, not tight: a child with tight constraints
        // becomes a relayout boundary and the row would not notice if its
        // content grows
        kids[i].layout(
          BoxConstraints(
            minWidth: ws[i],
            maxWidth: ws[i],
            minHeight: h,
            maxHeight: constraints.maxHeight,
          ),
          parentUsesSize: true,
        );
        (kids[i].parentData! as _BlockParentData).offset = Offset(x, 0);
        x += ws[i] + _gap;
      }
    }
    return constraints.constrain(Size(constraints.maxWidth, h));
  }

  Size _lay(RenderBox child, BoxConstraints c) {
    child.layout(c, parentUsesSize: true);
    return child.size;
  }

  @override
  void performLayout() => size = _layout(constraints, dry: false);

  @override
  Size computeDryLayout(BoxConstraints constraints) => _layout(constraints, dry: true);

  @override
  double computeMinIntrinsicWidth(double height) =>
      _kids.fold(0.0, (a, c) => a + c.getMinIntrinsicWidth(height)) +
      _gap * math.max(0, childCount - 1);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _kids.fold(0.0, (a, c) => a + c.getMaxIntrinsicWidth(height)) +
      _gap * math.max(0, childCount - 1);

  double _maxHeight(double width, double Function(RenderBox, double) f) {
    final kids = _kids;
    if (kids.isEmpty || !width.isFinite) {
      return kids.fold(0.0, (a, c) => math.max(a, f(c, double.infinity)));
    }
    final ws = _widths(width, kids.length);
    var h = 0.0;
    for (var i = 0; i < kids.length; i++) {
      h = math.max(h, f(kids[i], ws[i]));
    }
    return h;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _maxHeight(width, (c, w) => c.getMinIntrinsicHeight(w));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _maxHeight(width, (c, w) => c.getMaxIntrinsicHeight(w));

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
