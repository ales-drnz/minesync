// Children one below the other or one after the other.
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../shape/pixel_grid.dart';

/// Children one below the other, [gap] dp apart, as wide as the space.
class MsStack extends StatelessWidget {
  const MsStack({
    super.key,
    required this.children,
    this.gap = 16,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
    this.fillLast = false,
  });

  final List<Widget> children;

  /// In dp.
  final double gap;
  final CrossAxisAlignment crossAxisAlignment;

  /// With a height imposed by the parent (a column of `MsEqualRow`) the last
  /// child stretches to the bottom.
  final bool fillLast;

  @override
  Widget build(BuildContext context) => fillLast
      ? MsFillColumn(gap: gap, crossAxisAlignment: crossAxisAlignment, children: children)
      : Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: crossAxisAlignment,
          spacing: PixelScope.of(context).d(gap),
          children: children,
        );
}

/// Children one after the other, [gap] dp apart, that go to a new line when
/// they do not fit: chips, buttons.
class MsWrap extends StatelessWidget {
  const MsWrap({super.key, required this.children, this.gap = 8, this.end = false});

  final List<Widget> children;

  /// In dp.
  final double gap;

  /// Against the right edge.
  final bool end;

  @override
  Widget build(BuildContext context) {
    final d = PixelScope.of(context).d(gap);
    return Wrap(
      spacing: d,
      runSpacing: d,
      alignment: end ? WrapAlignment.end : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }
}

class _BlockParentData extends ContainerBoxParentData<RenderBox> {}

/// What an [MsFillColumn] does with the extra height when the parent
/// imposes a minimum height.
enum MsFill {
  /// Nothing: the children stay on top, the extra space stays empty below.
  none,

  /// The last child stretches to the bottom (gets the rest as minimum height).
  expandLast,

  /// The last child keeps its height but goes to the bottom (footer of a
  /// panel).
  pushLast,
}

/// Column with [gap] dp between children. With free or only bounded
/// height it is like a `Column(mainAxisSize: min)`; with an imposed minimum
/// height it fills it according to [fill].
class MsFillColumn extends StatelessWidget {
  const MsFillColumn({
    super.key,
    required this.children,
    this.fill = MsFill.expandLast,
    this.gap = 0,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
  });

  final List<Widget> children;
  final MsFill fill;

  /// Distance between children in dp.
  final double gap;

  /// Horizontal alignment of the children ([CrossAxisAlignment.baseline] is
  /// not supported and acts as start).
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) => _FillColumn(
    fill: fill,
    gap: PixelScope.of(context).d(gap),
    cross: crossAxisAlignment,
    children: children,
  );
}

class _FillColumn extends MultiChildRenderObjectWidget {
  const _FillColumn({required this.fill, required this.gap, required this.cross, super.children});

  final MsFill fill;
  final double gap;
  final CrossAxisAlignment cross;

  @override
  _RenderFillColumn createRenderObject(BuildContext context) =>
      _RenderFillColumn(fill: fill, gap: gap, cross: cross);

  @override
  void updateRenderObject(BuildContext context, _RenderFillColumn renderObject) {
    renderObject
      ..fill = fill
      ..gap = gap
      ..cross = cross;
  }
}

class _RenderFillColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _BlockParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _BlockParentData> {
  _RenderFillColumn({required MsFill fill, required double gap, required CrossAxisAlignment cross})
    : _fill = fill,
      _gap = gap,
      _cross = cross;

  MsFill _fill;
  set fill(MsFill v) {
    if (v == _fill) return;
    _fill = v;
    markNeedsLayout();
  }

  double _gap;
  set gap(double v) {
    if (v == _gap) return;
    _gap = v;
    markNeedsLayout();
  }

  CrossAxisAlignment _cross;
  set cross(CrossAxisAlignment v) {
    if (v == _cross) return;
    _cross = v;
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

  bool get _stretch => _cross == CrossAxisAlignment.stretch;

  BoxConstraints _childConstraints(BoxConstraints c) => _stretch && c.hasBoundedWidth
      ? BoxConstraints.tightFor(width: c.maxWidth)
      : BoxConstraints(maxWidth: c.maxWidth);

  Size _layout(BoxConstraints constraints, {required bool dry}) {
    final kids = _kids;
    // the parent imposes a minimum height to fill
    final tight = constraints.minHeight > 0 && constraints.minHeight.isFinite;
    final cc = _childConstraints(constraints);
    Size lay(RenderBox k, BoxConstraints c) {
      if (dry) return k.getDryLayout(c);
      k.layout(c, parentUsesSize: true);
      return k.size;
    }

    final sizes = <Size>[];
    final gaps = _gap * math.max(0, kids.length - 1);
    var used = gaps;
    for (var i = 0; i < kids.length; i++) {
      final last = i == kids.length - 1;
      if (last && tight && _fill == MsFill.expandLast) {
        final h = math.max(0.0, constraints.minHeight - used);
        sizes.add(lay(kids[i], cc.copyWith(minHeight: math.min(h, cc.maxHeight))));
      } else {
        sizes.add(lay(kids[i], cc));
      }
      used += sizes.last.height;
    }
    final maxChildW = sizes.fold(0.0, (a, s) => math.max(a, s.width));
    final w = _stretch && constraints.hasBoundedWidth ? constraints.maxWidth : maxChildW;
    final size = constraints.constrain(Size(w, used));
    if (!dry) {
      var y = 0.0;
      for (var i = 0; i < kids.length; i++) {
        final s = sizes[i];
        final last = i == kids.length - 1;
        if (last && tight && _fill == MsFill.pushLast) y = math.max(y, size.height - s.height);
        final x = switch (_cross) {
          CrossAxisAlignment.center => (size.width - s.width) / 2,
          CrossAxisAlignment.end => size.width - s.width,
          _ => 0.0,
        };
        (kids[i].parentData! as _BlockParentData).offset = Offset(x, y);
        y += s.height + _gap;
      }
    }
    return size;
  }

  @override
  void performLayout() => size = _layout(constraints, dry: false);

  @override
  Size computeDryLayout(BoxConstraints constraints) => _layout(constraints, dry: true);

  @override
  double computeMinIntrinsicWidth(double height) =>
      _kids.fold(0.0, (a, c) => math.max(a, c.getMinIntrinsicWidth(double.infinity)));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _kids.fold(0.0, (a, c) => math.max(a, c.getMaxIntrinsicWidth(double.infinity)));

  @override
  double computeMinIntrinsicHeight(double width) =>
      _kids.fold(0.0, (a, c) => a + c.getMinIntrinsicHeight(width)) +
      _gap * math.max(0, childCount - 1);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _kids.fold(0.0, (a, c) => a + c.getMaxIntrinsicHeight(width)) +
      _gap * math.max(0, childCount - 1);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
