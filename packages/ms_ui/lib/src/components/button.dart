// The button: one widget for the tonal, primary, danger, text and icon ones.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/step_clock.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'pressable.dart';
import 'tooltip.dart';

enum MsButtonVariant {
  /// The ordinary action.
  tonal,

  /// The one action of a view; on a slab or notice, its accent.
  primary,

  /// Replaces, releases or deletes.
  danger,

  /// No surface at rest: Cancel, Discard, the way back.
  text,
}

/// 32, 40 and 56 dp high; at least 48 on a phone and for fingers.
enum MsButtonSize { small, medium, large }

/// What a container asks of the buttons in it: [size] where they do not say,
/// [dense] for corners one step smaller among many stepped things.
class MsButtonScope extends InheritedWidget {
  const MsButtonScope({super.key, this.size, this.dense = false, required super.child});

  final MsButtonSize? size;
  final bool dense;

  static MsButtonScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MsButtonScope>();

  @override
  bool updateShouldNotify(MsButtonScope old) => old.size != size || old.dense != dense;
}

/// A button with a [label], or [MsButton.icon] with a name and a tooltip.
///
/// Disabled when [onPressed] is null. While [loading] it keeps the focus and
/// its width but does nothing. A primary button is large unless [size] says
/// otherwise; a danger one too.
class MsButton extends StatelessWidget {
  const MsButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailingIcon,
    this.variant = MsButtonVariant.tonal,
    this.size,
    this.loading = false,
    this.expand = false,
    this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
    this.forcedStates,
  }) : _iconOnly = false,
       tooltip = null;

  /// Only [icon]; [label] is its name for a screen reader and its tooltip
  /// ([tooltip] says something else, an empty one shows none).
  const MsButton.icon({
    super.key,
    required MsIconData this.icon,
    required this.label,
    required this.onPressed,
    this.tooltip,
    this.variant = MsButtonVariant.tonal,
    this.size,
    this.loading = false,
    this.focusNode,
    this.autofocus = false,
    this.forcedStates,
  }) : _iconOnly = true,
       trailingIcon = null,
       expand = false,
       semanticLabel = null;

  final String label;
  final VoidCallback? onPressed;
  final MsIconData? icon;
  final MsIconData? trailingIcon;
  final MsButtonVariant variant;
  final MsButtonSize? size;
  final bool loading;

  /// As wide as the space there is.
  final bool expand;

  /// Read instead of [label].
  final String? semanticLabel;
  final String? tooltip;
  final FocusNode? focusNode;
  final bool autofocus;
  final MsStates? forcedStates;
  final bool _iconOnly;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final scope = MsButtonScope.maybeOf(context);
    final slab = MsSurfaceScope.slabOf(context);
    final strong = variant == MsButtonVariant.primary || variant == MsButtonVariant.danger;
    final size =
        this.size ??
        (_iconOnly ? null : scope?.size) ??
        (strong && !_iconOnly ? MsButtonSize.large : MsButtonSize.medium);
    final touch = MsTheme.touchOf(context);
    final height = switch (size) {
      MsButtonSize.small => touch ? 48.0 : 32.0,
      MsButtonSize.medium => touch ? 48.0 : 40.0,
      MsButtonSize.large => 56.0,
    };
    final (pad, iconSize, role) = switch (size) {
      MsButtonSize.small => (12.0, 16.0, MsTextRole.labelS),
      MsButtonSize.medium => (16.0, 24.0, MsTextRole.label),
      MsButtonSize.large => (24.0, 24.0, MsTextRole.titleS),
    };
    final (rest, hover, down) = switch (size) {
      MsButtonSize.large => (3, 4, 2),
      _ when size == MsButtonSize.small || (scope?.dense ?? false) => (1, 2, 1),
      _ => (2, 3, 1),
    };
    final (Color? bg, Color ink) = switch (variant) {
      MsButtonVariant.tonal =>
        slab == null ? (c.surfaceContainerHighest, c.onSurface) : (slab.tonal, slab.ink),
      MsButtonVariant.primary =>
        slab == null ? (c.primary, c.onPrimary) : (slab.accent, slab.onAccent),
      MsButtonVariant.danger => (c.error, c.onError),
      MsButtonVariant.text => (null, MsSurfaceScope.inkOf(context)),
    };
    final enabled = onPressed != null || loading;

    Widget content(BuildContext context) {
      final dots = loading ? MsDots(ink) : null;
      if (_iconOnly) {
        return SizedBox.square(
          dimension: g.d(height),
          child: Center(child: dots ?? MsIcon(icon!, size: iconSize)),
        );
      }
      // without an icon the dots take their room from the padding, half a side
      final bare = loading && icon == null;
      final gap = bare && size != MsButtonSize.large ? 4.0 : 8.0;
      final side = bare ? math.max(4.0, pad - (20 + gap) / 2) : pad;
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: g.d(height)),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: g.d(side), vertical: g.d(4)),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (dots != null)
                bare
                    ? dots
                    : SizedBox(
                        width: g.d(iconSize),
                        child: Center(child: dots),
                      )
              else if (icon != null)
                MsIcon(icon!, size: iconSize),
              if (loading || icon != null) SizedBox(width: g.d(gap)),
              Flexible(
                child: Text(
                  label,
                  style: MsTheme.textOf(context, role, color: ink),
                  textAlign: TextAlign.center,
                ),
              ),
              if (trailingIcon != null) ...[
                SizedBox(width: g.d(8)),
                MsIcon(trailingIcon!, size: iconSize),
              ],
            ],
          ),
        ),
      );
    }

    Widget button = MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onPressed != null && !loading,
        label: semanticLabel ?? label,
        child: MsPressable(
          enabled: enabled,
          onPressed: loading ? null : onPressed,
          focusNode: focusNode,
          autofocus: autofocus,
          forced: forcedStates,
          builder: (context, s) => ExcludeSemantics(
            child: MsSurface(
              corners: MsCorners.all(s.pressed ? down : (s.hovered ? hover : rest)),
              color: bg ?? (s.focused ? slab?.slab ?? c.surfaceContainerHigh : null),
              ink: ink,
              overlay: s.overlay,
              focused: s.focused,
              child: content(context),
            ),
          ),
        ),
      ),
    );
    if (!enabled) button = Opacity(opacity: .38, child: button);
    final tip = _iconOnly ? tooltip ?? label : '';
    return tip.isEmpty ? button : MsTooltip(message: tip, child: button);
  }
}

/// Three cells that pulse one after the other: something is going on. 20 dp wide.
class MsDots extends StatelessWidget {
  const MsDots(this.color, {super.key});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final u = PixelScope.of(context).unit;
    return MsStepClock(
      steps: 6,
      every: const Duration(milliseconds: 200),
      builder: (context, step) => Row(
        mainAxisSize: MainAxisSize.min,
        spacing: u,
        children: [
          for (var i = 0; i < 3; i++)
            ColoredBox(
              color: color.withValues(alpha: (step + 6 - i) % 6 < 3 ? 1 : .25),
              child: SizedBox.square(dimension: u),
            ),
        ],
      ),
    );
  }
}
