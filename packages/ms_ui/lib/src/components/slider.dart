// A quantity on a scale: memory, limits.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../shape/pixel_grid.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'pressable.dart';

/// A slider as wide as the space, 48 dp high.
///
/// [value] goes from [min] to [max], in multiples of [step] if given. The
/// arrows move by a step, Page Up and Page Down by a tenth, Home and End to the
/// ends. Disabled when [onChanged] is null.
class MsSlider extends StatefulWidget {
  const MsSlider({
    super.key,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.min = 0,
    this.max = 1,
    this.step,
    this.semanticFormatter,
    this.focusNode,
    this.autofocus = false,
    this.forcedStates,
  }) : assert(max > min);

  final double value;
  final ValueChanged<double>? onChanged;
  final String semanticLabel;
  final double min;
  final double max;
  final double? step;

  /// The value in words for a screen reader; a percentage without it.
  final String Function(double value)? semanticFormatter;
  final FocusNode? focusNode;
  final bool autofocus;
  final MsStates? forcedStates;

  @override
  State<MsSlider> createState() => _MsSliderState();
}

class _Nudge extends Intent {
  const _Nudge(this.delta);

  final double delta;
}

class _MsSliderState extends State<MsSlider> {
  bool _focus = false;

  double get _range => widget.max - widget.min;
  double get _step => widget.step ?? _range / 20;

  double _snap(double v) {
    final x = v.clamp(widget.min, widget.max);
    final s = widget.step;
    if (s == null || s <= 0) return x;
    return (widget.min + ((x - widget.min) / s).round() * s).clamp(widget.min, widget.max);
  }

  void _set(double v) {
    final x = _snap(v);
    if (x != widget.value) widget.onChanged?.call(x);
  }

  String _say(double v) =>
      widget.semanticFormatter?.call(v) ??
      '${(((v - widget.min) / _range).clamp(0.0, 1.0) * 100).round()}%';

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final enabled = widget.onChanged != null;
    final focused = widget.forcedStates?.focused ?? (_focus && enabled);
    final big = _range / 10;
    final t = ((widget.value - widget.min) / _range).clamp(0.0, 1.0);
    return Semantics(
      slider: true,
      enabled: enabled,
      label: widget.semanticLabel,
      value: _say(widget.value),
      increasedValue: enabled ? _say(_snap(widget.value + _step)) : null,
      decreasedValue: enabled ? _say(_snap(widget.value - _step)) : null,
      onIncrease: enabled ? () => _set(widget.value + _step) : null,
      onDecrease: enabled ? () => _set(widget.value - _step) : null,
      child: FocusableActionDetector(
        enabled: enabled,
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.forbidden,
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        shortcuts: {
          const SingleActivator(LogicalKeyboardKey.arrowRight): _Nudge(_step),
          const SingleActivator(LogicalKeyboardKey.arrowUp): _Nudge(_step),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): _Nudge(-_step),
          const SingleActivator(LogicalKeyboardKey.arrowDown): _Nudge(-_step),
          const SingleActivator(LogicalKeyboardKey.pageUp): _Nudge(big),
          const SingleActivator(LogicalKeyboardKey.pageDown): _Nudge(-big),
          const SingleActivator(LogicalKeyboardKey.home): _Nudge(-_range),
          const SingleActivator(LogicalKeyboardKey.end): _Nudge(_range),
        },
        actions: {_Nudge: CallbackAction<_Nudge>(onInvoke: (n) => _set(widget.value + n.delta))},
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.hasBoundedWidth ? box.maxWidth : g.d(280);
            final handle = g.d(8);
            void at(Offset p) => _set(
              widget.min + ((p.dx - handle / 2) / (width - handle)).clamp(0.0, 1.0) * _range,
            );
            final x = g.snap((width - handle) * t);
            final gap = g.d(4);
            final fill = enabled ? c.primary : c.outline;
            Widget part(double left, double right, double height, Color color) => Positioned(
              left: left,
              width: (right - left).clamp(0.0, width),
              top: g.d((48 - height) / 2),
              height: g.d(height),
              child: MsSurface(color: color),
            );
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: enabled ? (d) => at(d.localPosition) : null,
              onHorizontalDragUpdate: enabled ? (d) => at(d.localPosition) : null,
              child: SizedBox(
                width: width,
                height: g.d(48),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (x > gap) part(0, x - gap, 16, fill),
                    if (x + handle + gap < width) part(x + handle + gap, width, 16, c.outline),
                    if (focused)
                      Positioned(
                        left: x - gap,
                        width: handle + gap * 2,
                        top: 0,
                        height: g.d(48),
                        child: MsSurface(color: MsSurfaceScope.focusOf(context)),
                      ),
                    part(x, x + handle, 40, fill),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
