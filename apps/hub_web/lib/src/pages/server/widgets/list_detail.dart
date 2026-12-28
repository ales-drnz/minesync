// A list with what is chosen in it at the right; on a phone, in its place.
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../state/hub_state.dart';

/// Keeps in the address what a [ListDetail] has open: direct links and a reload
/// find it again. On a phone opening it is a step, and Back returns to the
/// list; beside the list the address only follows the choice.
mixin DetailInAddress<T extends StatefulWidget> on State<T> {
  /// The step before the detail is the list.
  bool _stepped = false;

  /// Goes to [url]; [over] when a detail is already open.
  void openDetail(String url, {required bool over}) {
    final phone = MsTheme.phoneOf(context);
    if (!phone) _stepped = false;
    if (over || !phone) return _replace(url);
    _stepped = true;
    context.go(url);
  }

  /// Back to the [list], its address.
  void closeDetail(String list) {
    if (!_stepped || !MsTheme.phoneOf(context)) return _replace(list);
    HubStateScope.read(context).platform.back();
  }

  void _replace(String url) => Router.neglect(context, () => context.go(url));
}

/// [list], and [detail] beside it, which stays on the screen while a long list
/// scrolls. On a phone [detail] takes the place of the list while [open], with
/// a button to go [back] to where the list was.
class ListDetail extends StatefulWidget {
  const ListDetail({
    super.key,
    required this.list,
    required this.detail,
    required this.open,
    required this.back,
    required this.onBack,
    this.flex = (2, 3),
  });

  final Widget list;
  final Widget? detail;
  final bool open;

  /// Name of the list.
  final String back;
  final VoidCallback onBack;

  /// Widths of the list and of the detail.
  final (int, int) flex;

  @override
  State<ListDetail> createState() => _ListDetailState();
}

class _ListDetailState extends State<ListDetail> {
  /// Where the page was when the detail opened.
  double? _from;

  ScrollPosition? get _page => Scrollable.maybeOf(context, axis: Axis.vertical)?.position;

  bool get _over => MsTheme.phoneOf(context) && widget.open && widget.detail != null;

  @override
  void didUpdateWidget(ListDetail old) {
    super.didUpdateWidget(old);
    if (!MsTheme.phoneOf(context) || old.open == widget.open) return;
    final page = _page;
    if (page == null) return;
    if (widget.open) _from = page.pixels;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.open) {
        final top = RenderAbstractViewport.of(
          context.findRenderObject()!,
        ).getOffsetToReveal(context.findRenderObject()!, 0).offset;
        if (top < page.pixels) page.jumpTo(top);
      } else if (_from != null) {
        page.jumpTo(math.min(_from!, page.maxScrollExtent));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!MsTheme.phoneOf(context)) {
      return MsColumns(
        minWidth: 320,
        children: [
          (widget.flex.$1, widget.list),
          if (widget.detail != null) (widget.flex.$2, _Follow(page: _page, child: widget.detail)),
        ],
      );
    }
    return MsStack(
      gap: 0,
      children: [
        // the rows built and the filters stay
        Visibility(visible: !_over, maintainState: true, child: widget.list),
        if (_over)
          MsStack(
            gap: 8,
            children: [
              MsBackButton(label: widget.back, onPressed: widget.onBack),
              widget.detail!,
            ],
          ),
      ],
    );
  }
}

/// Moves its child down inside the row it is in, so that it stays on the
/// screen; the bottom of one taller than the screen.
class _Follow extends SingleChildRenderObjectWidget {
  const _Follow({required this.page, super.child});

  final ScrollPosition? page;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFollow(page, PixelScope.of(context).d(16));

  @override
  void updateRenderObject(BuildContext context, _RenderFollow render) => render
    ..page = page
    ..margin = PixelScope.of(context).d(16);
}

class _RenderFollow extends RenderProxyBox {
  _RenderFollow(this._page, this.margin);

  double margin;
  ScrollPosition? _page;

  set page(ScrollPosition? v) {
    if (v == _page) return;
    if (attached) _page?.removeListener(_moved);
    _page = v;
    if (attached) _page?.addListener(_moved);
    markNeedsPaint();
  }

  void _moved() {
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _page?.addListener(_moved);
  }

  @override
  void detach() {
    _page?.removeListener(_moved);
    super.detach();
  }

  double get _shift {
    final page = _page;
    final row = parent;
    if (page == null || !page.hasViewportDimension || row is! RenderBox) return 0;
    final top = RenderAbstractViewport.of(this).getOffsetToReveal(this, 0).offset;
    final tall = math.max(0, size.height + 2 * margin - page.viewportDimension);
    return (page.pixels + margin - top - tall)
        .clamp(0, math.max(0, row.size.height - size.height))
        .roundToDouble();
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      super.paint(context, offset + Offset(0, _shift));

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) =>
      transform.translateByDouble(0, _shift, 0, 1);

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => result.addWithPaintOffset(
    offset: Offset(0, _shift),
    position: position,
    hitTest: (result, at) => super.hitTest(result, position: at),
  );
}
