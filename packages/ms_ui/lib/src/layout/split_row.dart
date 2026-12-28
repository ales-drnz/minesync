// Text and its controls: side by side, or the controls below.
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../shape/pixel_grid.dart';

/// [start] with [end] at the right edge, or below it when less than [minStart]
/// dp would be left for [start], more with large text.
class MsSplitRow extends StatelessWidget {
  const MsSplitRow({
    super.key,
    required this.start,
    required this.end,
    this.minStart = 240,
    this.gap = 16,
    this.runGap = 12,
    this.endAtBottom = false,
  });

  final Widget start;
  final Widget end;

  /// Null: the longest word of [start], which is never broken.
  final double? minStart;

  /// Between the two side by side, in dp.
  final double gap;

  /// Between the two one below the other, in dp.
  final double runGap;

  /// Beside it [end] is level with the bottom of [start], not with its middle.
  final bool endAtBottom;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return _Split(
      min: switch (minStart) {
        null => null,
        final dp => MediaQuery.textScalerOf(context).scale(g.d(dp)),
      },
      gap: g.d(gap),
      runGap: g.d(runGap),
      endAtBottom: endAtBottom,
      children: [start, end],
    );
  }
}

class _Split extends MultiChildRenderObjectWidget {
  const _Split({
    required this.min,
    required this.gap,
    required this.runGap,
    required this.endAtBottom,
    super.children,
  });

  final double? min;
  final double gap;
  final double runGap;
  final bool endAtBottom;

  @override
  _RenderSplit createRenderObject(BuildContext context) =>
      _RenderSplit(min, gap, runGap, endAtBottom);

  @override
  void updateRenderObject(BuildContext context, _RenderSplit renderObject) =>
      renderObject._update(min, gap, runGap, endAtBottom);
}

class _SplitData extends ContainerBoxParentData<RenderBox> {}

class _RenderSplit extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SplitData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SplitData> {
  _RenderSplit(this._min, this._gap, this._runGap, this._endAtBottom);

  double? _min;
  double _gap;
  double _runGap;
  bool _endAtBottom;

  void _update(double? min, double gap, double runGap, bool endAtBottom) {
    if (min == _min && gap == _gap && runGap == _runGap && endAtBottom == _endAtBottom) return;
    _min = min;
    _gap = gap;
    _runGap = runGap;
    _endAtBottom = endAtBottom;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SplitData) child.parentData = _SplitData();
  }

  Size _layout(
    BoxConstraints c,
    Size Function(RenderBox, BoxConstraints) lay, {
    bool place = false,
  }) {
    final a = firstChild!;
    final b = lastChild!;
    final width = c.maxWidth;
    final end = lay(b, BoxConstraints(maxWidth: width));
    void put(RenderBox child, Offset at) {
      if (place) (child.parentData! as _SplitData).offset = at;
    }

    final left = width - end.width - _gap;
    if (!width.isFinite ||
        end.width == 0 ||
        left >= (_min ?? a.getMinIntrinsicWidth(double.infinity))) {
      final start = lay(
        a,
        width.isFinite
            ? BoxConstraints.tightFor(width: end.width == 0 ? width : left)
            : const BoxConstraints(),
      );
      final h = math.max(start.height, end.height);
      final size = c.constrain(Size(width.isFinite ? width : start.width + _gap + end.width, h));
      put(a, Offset(0, (size.height - start.height) / 2));
      put(b, Offset(size.width - end.width, (size.height - end.height) / (_endAtBottom ? 1 : 2)));
      return size;
    }
    final start = lay(a, BoxConstraints.tightFor(width: width));
    put(a, Offset.zero);
    put(b, Offset(0, start.height + _runGap));
    return c.constrain(Size(width, start.height + _runGap + end.height));
  }

  @override
  void performLayout() => size = _layout(constraints, (child, c) {
    child.layout(c, parentUsesSize: true);
    return child.size;
  }, place: true);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _layout(constraints, (child, c) => child.getDryLayout(c));

  @override
  double computeMinIntrinsicWidth(double height) =>
      math.max(firstChild!.getMinIntrinsicWidth(height), lastChild!.getMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      firstChild!.getMaxIntrinsicWidth(height) + _gap + lastChild!.getMaxIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) =>
      getDryLayout(BoxConstraints(maxWidth: width)).height;

  @override
  double computeMaxIntrinsicHeight(double width) => computeMinIntrinsicHeight(width);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
