// What a segmented group and tabs have in common: pieces 4 dp apart, one stop
// for the keyboard, arrows, Home and End.
import 'dart:ui' show SemanticsRole;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'pressable.dart';

/// One piece of a [MsGroupBar].
@immutable
final class MsGroupItem {
  const MsGroupItem({
    required this.label,
    this.count,
    this.icon,
    this.semanticLabel,
    this.enabled = true,
  });

  final String label;
  final String? count;
  final MsIconData? icon;
  final String? semanticLabel;
  final bool enabled;
}

/// The pieces of `MsSegmented` and `MsTabs`; use those.
class MsGroupBar extends StatefulWidget {
  const MsGroupBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
    required this.role,
    required this.semanticLabel,
    required this.itemSemantics,
    this.enabled = true,
    this.tabs = false,
    this.expand = false,
    this.forced = const {},
  });

  final List<MsGroupItem> items;

  /// Index of the chosen piece, -1 for none.
  final int selected;
  final ValueChanged<int> onSelect;
  final bool enabled;

  /// Of the whole group.
  final SemanticsRole role;
  final String semanticLabel;

  /// The look of tabs: 48 high, padding 20, chosen corners of 3.
  final bool tabs;

  /// As wide as the space: equal pieces, then in proportion, then in two
  /// columns or one below the other.
  final bool expand;
  final Map<int, MsStates> forced;

  /// Wraps a piece with its role.
  final Widget Function(int index, bool selected, String label, Widget child) itemSemantics;

  @override
  State<MsGroupBar> createState() => _MsGroupBarState();
}

class _MoveIntent extends Intent {
  const _MoveIntent(this.to, this.direction);

  final int to;
  final int direction;
}

class _MsGroupBarState extends State<MsGroupBar> {
  final _nodes = <FocusNode>[];

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  void _syncNodes() {
    while (_nodes.length < widget.items.length) {
      _nodes.add(FocusNode(debugLabel: 'MsGroup ${_nodes.length}'));
    }
    while (_nodes.length > widget.items.length) {
      _nodes.removeLast().dispose();
    }
  }

  void _move(_MoveIntent m) {
    final n = widget.items.length;
    for (var k = 0; k < n; k++) {
      final i = ((m.to + m.direction * k) % n + n) % n;
      if (!widget.items[i].enabled) continue;
      widget.onSelect(i);
      _nodes[i].requestFocus();
      final piece = _nodes[i].context;
      if (!widget.expand && piece != null) {
        // only the row of the group: the page stays where it is
        Scrollable.maybeOf(piece)?.position.ensureVisible(piece.findRenderObject()!, alignment: .5);
      }
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    _syncNodes();
    final g = PixelScope.of(context);
    final n = widget.items.length;
    final gap = g.d(4);
    if (!widget.expand) {
      return ClipRect(
        clipper: _Bleed(gap),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          // inside the scroll view, whose node would come between the group and
          // its pieces
          child: _named(
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: gap,
              children: [
                for (var i = 0; i < n; i++)
                  _piece(
                    context,
                    i,
                    MsCorners.horizontal(start: i == 0 ? 2 : 0, end: i == n - 1 ? 2 : 0),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return _named(
      LayoutBuilder(
        builder: (context, box) {
          final natural = [for (final i in widget.items) _width(context, i)];
          final widest = natural.fold<double>(0, (a, w) => w > a ? w : a);
          final gaps = gap * (n - 1);
          final equal = widest * n + gaps <= box.maxWidth;
          if (equal || natural.fold<double>(0, (a, w) => a + w) + gaps <= box.maxWidth) {
            return Row(
              spacing: gap,
              children: [
                for (var i = 0; i < n; i++)
                  Expanded(
                    flex: equal ? 1 : natural[i].ceil(),
                    child: _piece(
                      context,
                      i,
                      MsCorners.horizontal(start: i == 0 ? 2 : 0, end: i == n - 1 ? 2 : 0),
                    ),
                  ),
              ],
            );
          }
          final columns = n >= 4 && n.isEven && widest * 2 + gap <= box.maxWidth ? 2 : 1;
          final rows = n ~/ columns;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: gap,
            children: [
              for (var r = 0; r < rows; r++)
                Row(
                  spacing: gap,
                  children: [
                    for (var k = 0; k < columns; k++)
                      Expanded(
                        child: _piece(
                          context,
                          r * columns + k,
                          MsCorners(
                            r == 0 && k == 0 ? 2 : 0,
                            r == 0 && k == columns - 1 ? 2 : 0,
                            r == rows - 1 && k == columns - 1 ? 2 : 0,
                            r == rows - 1 && k == 0 ? 2 : 0,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _named(Widget child) => Semantics(
    role: widget.role,
    label: widget.semanticLabel,
    container: true,
    explicitChildNodes: true,
    child: child,
  );

  double get _pad => widget.tabs ? (MsTheme.phoneOf(context) ? 12 : 20) : 16;

  bool get _counts => !widget.tabs || !MsTheme.phoneOf(context);

  double _width(BuildContext context, MsGroupItem item) {
    final g = PixelScope.of(context);
    final p = TextPainter(
      text: TextSpan(
        style: MsTheme.textOf(context, MsTextRole.label),
        children: [
          TextSpan(text: item.label),
          if (item.count != null && _counts)
            TextSpan(text: item.count, style: MsTheme.textOf(context, MsTextRole.bodyS)),
        ],
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final w = p.width;
    p.dispose();
    final gaps = (item.icon == null ? 0 : 32) + (item.count == null || !_counts ? 0 : 8);
    return w.ceilToDouble() + g.d(_pad * 2 + gaps) + 1;
  }

  Widget _piece(BuildContext context, int i, MsCorners rest) {
    final item = widget.items[i];
    final chosen = i == widget.selected;
    final enabled = widget.enabled && item.enabled;
    final n = widget.items.length;
    _nodes[i].skipTraversal = i != (widget.selected < 0 ? 0 : widget.selected);
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final height = widget.tabs || MsTheme.touchOf(context) ? 48.0 : 40.0;
    final label =
        item.semanticLabel ?? (item.count == null ? item.label : '${item.label} (${item.count})');
    final ink = chosen ? c.onChosen : c.onSurfaceVariant;
    final piece = widget.itemSemantics(
      i,
      chosen,
      label,
      MsPressable(
        enabled: enabled,
        focusNode: _nodes[i],
        forced: widget.forced[i],
        onPressed: () => widget.onSelect(i),
        shortcuts: {
          ...msPressShortcuts,
          const SingleActivator(LogicalKeyboardKey.arrowRight): _MoveIntent(i + 1, 1),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): _MoveIntent(i - 1, -1),
          if (!widget.tabs) ...{
            const SingleActivator(LogicalKeyboardKey.arrowDown): _MoveIntent(i + 1, 1),
            const SingleActivator(LogicalKeyboardKey.arrowUp): _MoveIntent(i - 1, -1),
          },
          const SingleActivator(LogicalKeyboardKey.home): const _MoveIntent(0, 1),
          const SingleActivator(LogicalKeyboardKey.end): _MoveIntent(n - 1, -1),
        },
        actions: {_MoveIntent: CallbackAction<_MoveIntent>(onInvoke: _move)},
        builder: (context, s) => ExcludeSemantics(
          child: MsSurface(
            corners: chosen
                ? MsCorners.all(widget.tabs ? 3 : 2)
                : (s.pressed ? const MsCorners.all(1) : rest),
            color: chosen
                ? c.chosen
                : (MsSurfaceScope.raisedOf(context)
                      ? c.surfaceContainerHighest
                      : c.surfaceContainerHigh),
            ink: ink,
            overlay: s.overlay,
            focused: s.focused,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: g.d(height)),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: g.d(_pad), vertical: g.d(4)),
                child: Row(
                  mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: g.d(8),
                  children: [
                    if (item.icon != null) MsIcon(item.icon!),
                    Flexible(
                      child: Text(
                        item.label,
                        textAlign: TextAlign.center,
                        style: MsTheme.textOf(context, MsTextRole.label, color: ink),
                      ),
                    ),
                    if (item.count != null && _counts)
                      Text(
                        item.count!,
                        style: MsTheme.textOf(context, MsTextRole.bodyS, color: ink),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return enabled ? piece : Opacity(opacity: .38, child: piece);
  }
}

/// Clips a scrolling group but leaves room for the focus shape.
class _Bleed extends CustomClipper<Rect> {
  const _Bleed(this.by);

  final double by;

  @override
  Rect getClip(Size size) => (Offset.zero & size).inflate(by);

  @override
  bool shouldReclip(_Bleed old) => old.by != by;
}
