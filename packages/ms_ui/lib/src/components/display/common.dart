// Internal helpers of the display components: composition of CSS
// semi-transparent colours into solid colours, dashed outlines, width
// rounded to the unit and hover/focus/press handling.
//
// Not exported from the barrel: public components use it internally.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../pixel/grid.dart';
import '../../pixel/render.dart';
import '../../theme.dart';

/// Composes [fg] (with extra opacity [opacity]) over [bg] and returns a
/// solid colour: the pixel look does not allow blending left to the engine.
Color msBlend(Color fg, Color bg, [double opacity = 1]) =>
    Color.alphaBlend(opacity >= 1 ? fg : fg.withValues(alpha: fg.a * opacity), bg);

/// Extra outlines on [PixelCanvas].
extension MsPixelCanvasX on PixelCanvas {
  /// Dashed outline of thickness [t] AROUND the given rectangle (like
  /// `outline: 2px dashed`): dashes of [dash] px separated by [gap] px,
  /// corners always filled.
  void dashedOutline(
    num x,
    num y,
    num w,
    num h,
    Color color, {
    num t = 2,
    num dash = 4,
    num gap = 4,
  }) {
    void run(num from, num len, void Function(num p, num l) draw) {
      for (num p = 0; p < len; p += dash + gap) {
        final l = (len - p) < dash ? len - p : dash;
        draw(from + p, l);
      }
    }

    final ow = w + 2 * t;
    final oh = h + 2 * t;
    run(x - t, ow, (p, l) {
      rect(p, y - t, l, t, color);
      rect(p, y + h, l, t, color);
    });
    run(y - t, oh, (p, l) {
      rect(x - t, p, t, l, color);
      rect(x + w, p, t, l, color);
    });
    // filled corners
    rect(x + w, y - t, t, t, color);
    rect(x - t, y + h, t, t, color);
    rect(x + w, y + h, t, t, color);
  }

  /// 8×8 accent square with a 2,2 shadow (::before of titles and eyebrows).
  void accentSquare(num x, num y, Color face, Color shadow) {
    rect(x + 2, y + 2, 8, 8, shadow);
    rect(x, y, 8, 8, face);
  }
}

/// Available width rounded down to the grid unit: "block" boxes (panels,
/// cards, bars) fill the parent without landing on half units.
class MsUnitWidth extends StatelessWidget {
  const MsUnitWidth({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        if (!c.hasBoundedWidth) return child;
        final w = (c.maxWidth / g.unit + 1e-6).floorToDouble() * g.unit;
        return SizedBox(width: w, child: child);
      },
    );
  }
}

/// Visual state of an interactive element.
@immutable
class MsPressState {
  const MsPressState({
    this.hovered = false,
    this.pressed = false,
    this.focused = false,
    this.enabled = true,
  });

  final bool hovered;
  final bool pressed;
  final bool focused;
  final bool enabled;

  @override
  bool operator ==(Object other) =>
      other is MsPressState &&
      other.hovered == hovered &&
      other.pressed == pressed &&
      other.focused == focused &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(hovered, pressed, focused, enabled);
}

/// Handles hover, keyboard focus, press and activation (click, Enter,
/// Space) and passes the state to [builder]. The `force*` states impose it
/// (mockups and goldens, like the canvas' `.is-hover` classes).
class MsPressable extends StatefulWidget {
  const MsPressable({
    super.key,
    required this.builder,
    this.onTap,
    this.enabled = true,
    this.forceHover = false,
    this.forcePressed = false,
    this.forceFocus = false,
    this.focusNode,
    this.autofocus = false,
  });

  final Widget Function(BuildContext context, MsPressState state) builder;
  final VoidCallback? onTap;
  final bool enabled;
  final bool forceHover;
  final bool forcePressed;
  final bool forceFocus;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  State<MsPressable> createState() => _MsPressableState();
}

class _MsPressableState extends State<MsPressable> {
  bool _hover = false;
  bool _down = false;
  bool _focus = false;

  bool get _active => widget.enabled && widget.onTap != null;

  void _activate() {
    if (_active) widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final state = MsPressState(
      hovered: widget.forceHover || (_active && _hover),
      pressed: widget.forcePressed || (_active && _down),
      focused: widget.forceFocus || (_active && _focus),
      enabled: widget.enabled,
    );
    final child = widget.builder(context, state);
    if (!_active) return child;
    return FocusableActionDetector(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      mouseCursor: SystemMouseCursors.click,
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _activate();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: _activate,
        child: child,
      ),
    );
  }
}

/// Vertical shift animated in whole-physical-pixel steps (card hover and
/// press): [target] in design px, duration [duration], immediate with
/// reduced motion.
class MsPixelShift extends StatefulWidget {
  const MsPixelShift({
    super.key,
    required this.target,
    required this.duration,
    required this.builder,
  });

  final double target;
  final Duration duration;
  final Widget Function(BuildContext context, int shiftPhys) builder;

  @override
  State<MsPixelShift> createState() => _MsPixelShiftState();
}

class _MsPixelShiftState extends State<MsPixelShift> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  double _from = 0;
  double _to = 0;

  @override
  void initState() {
    super.initState();
    _from = _to = widget.target;
  }

  @override
  void didUpdateWidget(MsPixelShift old) {
    super.didUpdateWidget(old);
    if (widget.target == _to) return;
    _from = _current;
    _to = widget.target;
    if (MsTheme.reducedMotionOf(context) || widget.duration == Duration.zero) {
      _from = _to;
      _c.value = 1;
    } else {
      _c
        ..duration = widget.duration
        ..forward(from: 0);
    }
  }

  double get _current => _from + (_to - _from) * const Cubic(.2, .8, .2, 1).transform(_c.value);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => widget.builder(context, (_current / 2 * g.unitPx).round()),
    );
  }
}

/// Table row decoration: 2 px bottom line aligned to physical pixels
/// (`box-shadow: inset 0 -2px 0 0`).
class MsBottomLine extends Decoration {
  const MsBottomLine(this.color, this.grid);

  final Color color;
  final PixelGrid grid;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _BottomLinePainter(this);

  @override
  bool operator ==(Object other) =>
      other is MsBottomLine && other.color == color && other.grid == grid;

  @override
  int get hashCode => Object.hash(color, grid);
}

class _BottomLinePainter extends BoxPainter {
  _BottomLinePainter(this.d);
  final MsBottomLine d;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    final g = d.grid;
    final l = g.snap(offset.dx);
    final r = g.snap(offset.dx + size.width);
    final b = g.snap(offset.dy + size.height);
    canvas.drawRect(
      Rect.fromLTRB(l, b - g.d(2), r, b),
      Paint()
        ..color = d.color
        ..isAntiAlias = false,
    );
  }
}

/// Two-step blink (`ms-blink`: on, then muted at half [period]). A timer
/// changes [value] only at the steps: an AnimationController would ask
/// for a frame at every screen refresh for a drawing that changes twice
/// per period.
final class MsBlink extends ChangeNotifier {
  MsBlink(this.period);

  final Duration period;
  Timer? _timer;

  /// 0 on, 0.75 muted (like the value of an animation at half).
  double value = 0;

  bool get isAnimating => _timer != null;

  void repeat() {
    _timer ??= Timer.periodic(period ~/ 2, (_) {
      value = value < .5 ? .75 : 0;
      notifyListeners();
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    if (value != 0) {
      value = 0;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
