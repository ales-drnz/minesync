// The one primitive of everything that can be pressed: pointer, keyboard and
// focus. What it looks like is up to the component.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme.dart';

/// Interaction states of a control. Given as `forcedStates` they replace the
/// live ones: galleries and goldens.
@immutable
final class MsStates {
  const MsStates({this.hovered = false, this.pressed = false, this.focused = false});

  static const hover = MsStates(hovered: true);
  static const press = MsStates(hovered: true, pressed: true);
  static const focus = MsStates(focused: true);

  final bool hovered;
  final bool pressed;

  /// Focused from the keyboard: the focus shape is shown.
  final bool focused;

  /// How much of the ink covers the surface: 8 % hovered, 12 % pressed.
  double get overlay => pressed ? .12 : (hovered ? .08 : 0);

  @override
  bool operator ==(Object other) =>
      other is MsStates &&
      other.hovered == hovered &&
      other.pressed == pressed &&
      other.focused == focused;

  @override
  int get hashCode => Object.hash(hovered, pressed, focused);

  @override
  String toString() => 'MsStates(hovered: $hovered, pressed: $pressed, focused: $focused)';
}

/// Enter and Space press the control that has the focus.
const Map<ShortcutActivator, Intent> msPressShortcuts = {
  SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
};

/// Pointer, keyboard and focus of a control; [builder] draws its states.
class MsPressable extends StatefulWidget {
  const MsPressable({
    super.key,
    required this.onPressed,
    required this.builder,
    this.enabled = true,
    this.focusNode,
    this.autofocus = false,
    this.forced,
    this.shortcuts,
    this.actions,
    this.focusable = true,
    this.childrenFocusable = false,
  });

  /// Null: it can be focused but does nothing (a button that is loading).
  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, MsStates states) builder;

  /// Reachable from the keyboard and sensitive to the pointer.
  final bool enabled;
  final FocusNode? focusNode;
  final bool autofocus;
  final MsStates? forced;

  /// Instead of [msPressShortcuts].
  final Map<ShortcutActivator, Intent>? shortcuts;
  final Map<Type, Action<Intent>>? actions;

  /// False: pointer only, because the focus is on something inside.
  final bool focusable;

  /// True when it contains other controls (a row with a button).
  final bool childrenFocusable;

  @override
  State<MsPressable> createState() => _MsPressableState();
}

class _MsPressableState extends State<MsPressable> with SingleTickerProviderStateMixin {
  bool _hover = false;
  bool _focus = false;
  bool _down = false;
  bool _key = false;

  // a key stroke shows the pressed state for a moment
  AnimationController? _flash;

  bool get _active => widget.enabled && widget.onPressed != null;

  @override
  void didUpdateWidget(MsPressable old) {
    super.didUpdateWidget(old);
    if (!_active) _down = _key = false;
    if (!widget.enabled) _hover = _focus = false;
  }

  @override
  void dispose() {
    _flash?.dispose();
    super.dispose();
  }

  void _set(VoidCallback change) {
    if (mounted) setState(change);
  }

  void _press() {
    if (!_active) return;
    if (!MsTheme.reducedMotionOf(context)) {
      final flash = _flash ??=
          AnimationController(vsync: this, duration: const Duration(milliseconds: 100))
            ..addStatusListener((s) {
              if (s == AnimationStatus.completed) _set(() => _key = false);
            });
      _set(() => _key = true);
      flash.forward(from: 0);
    }
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final pressed = _down || _key;
    final states =
        widget.forced ?? MsStates(hovered: _hover || pressed, pressed: pressed, focused: _focus);
    return FocusableActionDetector(
      enabled: widget.enabled && widget.focusable,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      descendantsAreFocusable: widget.childrenFocusable,
      descendantsAreTraversable: widget.childrenFocusable,
      onShowFocusHighlight: (v) => _set(() => _focus = v),
      shortcuts: widget.shortcuts ?? msPressShortcuts,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _press()),
        ...?widget.actions,
      },
      child: MouseRegion(
        cursor: _active
            ? SystemMouseCursors.click
            : (widget.enabled ? MouseCursor.defer : SystemMouseCursors.forbidden),
        onEnter: (_) {
          if (widget.enabled) _set(() => _hover = true);
        },
        onExit: (_) => _set(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _active ? (_) => _set(() => _down = true) : null,
          onTapUp: _active ? (_) => _set(() => _down = false) : null,
          onTapCancel: _active ? () => _set(() => _down = false) : null,
          onTap: _active ? widget.onPressed : null,
          child: widget.builder(context, states),
        ),
      ),
    );
  }
}
