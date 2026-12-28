// Long lists inside a page: the rows are built as the page scrolls to them.
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Builds the first [step] of [count] rows, then as many again every time the
/// scroll comes within a screen of the last one. [builder] puts the rows in
/// their list, so any `Column` works. Without a scroll around it, all the rows
/// are built.
class LazyRows extends StatefulWidget {
  const LazyRows({super.key, required this.count, required this.row, required this.builder});

  final int count;
  final Widget Function(BuildContext context, int index) row;

  /// [all] is true when no row is missing.
  final Widget Function(BuildContext context, List<Widget> rows, {required bool all}) builder;

  static const step = 40;

  @override
  State<LazyRows> createState() => _LazyRowsState();
}

class _LazyRowsState extends State<LazyRows> {
  var _built = LazyRows.step;

  @override
  Widget build(BuildContext context) {
    final n = _built < widget.count ? _built : widget.count;
    return widget.builder(context, [
      for (var i = 0; i < n; i++)
        if (i == n - 1 && n < widget.count)
          _Last(
            key: ValueKey(n),
            onNear: () => setState(() => _built = n + LazyRows.step),
            child: widget.row(context, i),
          )
        else
          widget.row(context, i),
    ], all: n == widget.count);
  }
}

/// The last row built: says when the scroll is near it.
class _Last extends StatefulWidget {
  const _Last({super.key, required this.onNear, required this.child});
  final VoidCallback onNear;
  final Widget child;

  @override
  State<_Last> createState() => _LastState();
}

class _LastState extends State<_Last> {
  ScrollPosition? _position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _position?.removeListener(_check);
    _position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    _position?.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _position?.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (!mounted) return;
    final p = _position;
    final box = context.findRenderObject();
    if (p == null) return widget.onNear();
    if (box == null || !box.attached || !p.hasViewportDimension) return;
    final top = RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset;
    if (top < p.pixels + 2 * p.viewportDimension) widget.onNear();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
