// Lists that open over the page: the actions of "More" and the options of a
// select.
import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'button.dart';
import 'pressable.dart';

/// One action of an [MsMenu]; disabled when [onSelected] is null.
@immutable
final class MsMenuItem {
  const MsMenuItem({
    required this.label,
    required this.onSelected,
    this.icon,
    this.danger = false,
    this.selected = false,
  });

  final String label;
  final VoidCallback? onSelected;
  final MsIconData? icon;

  /// It deletes something.
  final bool danger;

  /// The option chosen now.
  final bool selected;
}

/// A button that opens a menu of actions: only an icon, or the [label] with an
/// arrow when [showLabel].
///
/// Up, Down, Home and End move, a letter goes to the next action that starts
/// with it, Enter and Space choose, Esc and Tab close.
class MsMenu extends StatelessWidget {
  const MsMenu({
    super.key,
    required this.label,
    required this.items,
    this.icon = MsIcons.more,
    this.showLabel = false,
    this.variant = MsButtonVariant.tonal,
    this.size,
    this.alignEnd = true,
  });

  final String label;
  final List<MsMenuItem> items;
  final MsIconData? icon;
  final bool showLabel;
  final MsButtonVariant variant;
  final MsButtonSize? size;

  /// Against the right edge of the button, not the left.
  final bool alignEnd;

  @override
  Widget build(BuildContext context) => MsMenuAnchor(
    items: items,
    alignEnd: alignEnd,
    builder: (context, open, focus, toggle) {
      final press = items.any((i) => i.onSelected != null) ? toggle : null;
      return Semantics(
        expanded: open,
        child: showLabel
            ? MsButton(
                label: label,
                icon: icon,
                trailingIcon: MsIcons.chevDown,
                variant: variant,
                size: size,
                focusNode: focus,
                onPressed: press,
              )
            : MsButton.icon(
                label: label,
                icon: icon ?? MsIcons.more,
                variant: variant,
                size: size,
                focusNode: focus,
                onPressed: press,
              ),
      );
    },
  );
}

/// The menu itself and its keyboard, for `MsMenu` and `MsSelect`; use those.
class MsMenuAnchor extends StatefulWidget {
  const MsMenuAnchor({
    super.key,
    required this.items,
    required this.builder,
    this.focusNode,
    this.alignEnd = false,
    this.semanticLabel,
  });

  final List<MsMenuItem> items;
  final FocusNode? focusNode;
  final bool alignEnd;
  final String? semanticLabel;

  /// The control that opens it: it takes `focus` and calls `toggle`.
  final Widget Function(BuildContext context, bool open, FocusNode focus, VoidCallback toggle)
  builder;

  @override
  State<MsMenuAnchor> createState() => _MsMenuAnchorState();
}

class _MsMenuAnchorState extends State<MsMenuAnchor> {
  final _portal = OverlayPortalController();
  final _scroll = ScrollController();
  // the menu takes the focus: keys arrive here wherever it was before
  final _menu = FocusNode(debugLabel: 'MsMenu');
  FocusNode? _own;
  int _at = -1;

  FocusNode get _anchor => widget.focusNode ?? (_own ??= FocusNode(debugLabel: 'MsMenuAnchor'));

  bool _can(int i) => widget.items[i].onSelected != null;

  @override
  void dispose() {
    _scroll.dispose();
    _menu.dispose();
    _own?.dispose();
    super.dispose();
  }

  int _next(int from, int by) {
    for (var i = from + by; i >= 0 && i < widget.items.length; i += by) {
      if (_can(i)) return i;
    }
    return from;
  }

  void _toggle() => _portal.isShowing ? _close() : _open();

  void _open() {
    final chosen = widget.items.indexWhere((i) => i.selected);
    setState(() => _at = chosen >= 0 && _can(chosen) ? chosen : _next(-1, 1));
    _portal.show();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_portal.isShowing) return;
      _menu.requestFocus();
      _reveal();
    });
  }

  void _close({bool refocus = true}) {
    if (!_portal.isShowing) return;
    _portal.hide();
    if (refocus) _anchor.requestFocus();
    setState(() {});
  }

  void _run(int i) {
    if (i < 0 || !_can(i)) return;
    final go = widget.items[i].onSelected!;
    _close();
    go();
  }

  void _go(int i) {
    setState(() => _at = i);
    _reveal();
  }

  void _reveal() {
    if (!_scroll.hasClients || _at < 0) return;
    final p = _scroll.position;
    final h = (p.maxScrollExtent + p.viewportDimension) / widget.items.length;
    p.jumpTo(p.pixels.clamp(math.max(0, (_at + 1) * h - p.viewportDimension), _at * h));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _go(_next(_at, 1));
      case LogicalKeyboardKey.arrowUp:
        _go(_next(_at, -1));
      case LogicalKeyboardKey.home:
        _go(_next(-1, 1));
      case LogicalKeyboardKey.end:
        _go(_next(widget.items.length, -1));
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter || LogicalKeyboardKey.space:
        // a key held down on the button must not choose at once
        if (e is KeyDownEvent) _run(_at);
      case LogicalKeyboardKey.escape:
        _close();
      case LogicalKeyboardKey.tab:
        _close(refocus: false);
        HardwareKeyboard.instance.isShiftPressed ? _anchor.previousFocus() : _anchor.nextFocus();
      default:
        final letter = e.character?.trim().toLowerCase() ?? '';
        if (letter.isEmpty) return KeyEventResult.ignored;
        final n = widget.items.length;
        for (var k = 1; k <= n; k++) {
          final i = (_at + k) % n;
          if (_can(i) && widget.items[i].label.toLowerCase().startsWith(letter)) {
            _go(i);
            break;
          }
        }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: _overlay,
    child: Builder(
      builder: (context) => widget.builder(context, _portal.isShowing, _anchor, _toggle),
    ),
  );

  Widget _overlay(BuildContext _) {
    final box = context.findRenderObject() as RenderBox?;
    final over = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || over == null) return const SizedBox.shrink();
    final g = PixelScope.of(context);
    final target = box.localToGlobal(Offset.zero, ancestor: over) & box.size;
    final width = math.max(g.d(272), widget.alignEnd ? 0.0 : target.width);
    return MsSurfaceScope.page(
      context,
      child: Stack(
        children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _close,
                onSecondaryTap: _close,
              ),
            ),
          ),
          Positioned.fill(
            child: CustomSingleChildLayout(
              delegate: _Below(target, width: width, gap: g.d(4), end: widget.alignEnd),
              child: Focus(
                focusNode: _menu,
                onKeyEvent: _onKey,
                onFocusChange: (v) {
                  if (!v) _close(refocus: false);
                },
                child: _panel(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    return Semantics(
      role: SemanticsRole.menu,
      label: widget.semanticLabel,
      container: true,
      explicitChildNodes: true,
      child: MsSurface(
        corners: const MsCorners.all(3),
        color: c.surfaceContainerHighest,
        ink: c.onSurface,
        child: Padding(
          padding: EdgeInsets.all(g.d(8)),
          child: SingleChildScrollView(
            controller: _scroll,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (var i = 0; i < widget.items.length; i++) _row(context, i)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, int i) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final it = widget.items[i];
    final on = _can(i);
    final ink = it.selected ? c.onSecondaryContainer : (it.danger ? c.error : c.onSurface);
    final row = Semantics(
      role: SemanticsRole.menuItem,
      container: true,
      selected: it.selected,
      enabled: on,
      label: it.label,
      onTap: on ? () => _run(i) : null,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: on ? SystemMouseCursors.click : SystemMouseCursors.forbidden,
        onEnter: (_) {
          if (on) setState(() => _at = i);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _run(i),
          child: MsSurface(
            corners: MsCorners.all(it.selected ? 3 : (i == _at ? 2 : 0)),
            color: it.selected ? c.secondaryContainer : null,
            ink: ink,
            overlay: i == _at ? MsStates.hover.overlay : 0,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: g.d(48)),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: g.d(12), vertical: g.d(8)),
                child: Row(
                  spacing: g.d(12),
                  children: [
                    if (it.icon != null) MsIcon(it.icon!),
                    Expanded(
                      child: Text(
                        it.label,
                        style: MsTheme.textOf(context, MsTextRole.label, color: ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return on ? row : Opacity(opacity: .38, child: row);
  }
}

/// Below the anchor, or above it where there is more room, inside the window.
class _Below extends SingleChildLayoutDelegate {
  _Below(this.target, {required this.width, required this.gap, required this.end});

  final Rect target;
  final double width;
  final double gap;
  final bool end;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) {
    final w = math.min(width, c.maxWidth - gap * 2);
    final room = math.max(c.maxHeight - target.bottom, target.top) - gap * 2;
    return BoxConstraints(minWidth: w, maxWidth: w, maxHeight: math.max(0, room));
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final below = target.bottom + gap + child.height + gap <= size.height;
    final x = end ? target.right - child.width : target.left;
    return Offset(
      x.clamp(gap, math.max(gap, size.width - child.width - gap)),
      below || target.top < size.height - target.bottom
          ? target.bottom + gap
          : target.top - gap - child.height,
    );
  }

  @override
  bool shouldRelayout(_Below old) =>
      old.target != target || old.width != width || old.gap != gap || old.end != end;
}
