// The tooltip: the name of a button that has only an icon.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';

/// Shows [message] near [child] after the pointer has been on it for
/// [waitDuration], or at once when it takes the focus from the keyboard; Esc
/// hides it. The message is also the semantic tooltip of [child].
class MsTooltip extends StatefulWidget {
  const MsTooltip({
    super.key,
    required this.message,
    required this.child,
    this.waitDuration = const Duration(milliseconds: 500),
  });

  final String message;
  final Widget child;
  final Duration waitDuration;

  @override
  State<MsTooltip> createState() => _MsTooltipState();
}

class _MsTooltipState extends State<MsTooltip> {
  final _portal = OverlayPortalController();
  Timer? _timer;
  bool _hover = false;
  bool _focus = false;

  @override
  void dispose() {
    _timer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  void _update() {
    _timer?.cancel();
    if (!_hover && !_focus) {
      if (_portal.isShowing) {
        HardwareKeyboard.instance.removeHandler(_onKey);
        _portal.hide();
      }
    } else if (_portal.isShowing) {
      return;
    } else if (_focus) {
      _show();
    } else {
      _timer = Timer(widget.waitDuration, () {
        if (mounted && _hover) _show();
      });
    }
  }

  void _show() {
    HardwareKeyboard.instance.addHandler(_onKey);
    _portal.show();
  }

  // Esc closes it wherever the focus is: the pointer alone may have opened it
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) return false;
    _hide();
    return true;
  }

  void _hide() {
    _hover = _focus = false;
    _update();
  }

  @override
  Widget build(BuildContext context) {
    // without an overlay (a bare test, a golden) there is only the semantics
    if (Overlay.maybeOf(context) == null) {
      return Semantics(tooltip: widget.message, child: widget.child);
    }
    return Semantics(
      tooltip: widget.message,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: _bubble,
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (v) {
            _focus = v && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
            _update();
          },
          child: Listener(
            onPointerDown: (_) => _hide(),
            child: MouseRegion(
              onEnter: (_) {
                _hover = true;
                _update();
              },
              onExit: (_) {
                _hover = false;
                _update();
              },
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }

  Widget _bubble(BuildContext overlay) {
    final box = context.findRenderObject() as RenderBox?;
    final over = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || over == null) return const SizedBox.shrink();
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: CustomSingleChildLayout(
          delegate: _Near(box.localToGlobal(Offset.zero, ancestor: over) & box.size, gap: g.d(8)),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: g.d(288)),
            child: MsSurface(
              corners: const MsCorners.all(1),
              color: c.inverseSurface,
              ink: c.inverseOnSurface,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: g.d(12), vertical: g.d(4)),
                child: Text(widget.message, style: MsTheme.textOf(context, MsTextRole.labelS)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Above the control and centred on it, below where there is no room, always
/// inside the window.
class _Near extends SingleChildLayoutDelegate {
  _Near(this.target, {required this.gap});

  final Rect target;
  final double gap;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) {
    final above = target.top - gap - child.height;
    final x = target.center.dx - child.width / 2;
    final most = size.width - child.width - gap;
    return Offset(x.clamp(gap, most < gap ? gap : most), above < 0 ? target.bottom + gap : above);
  }

  @override
  bool shouldRelayout(_Near old) => old.target != target || old.gap != gap;
}
