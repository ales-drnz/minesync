// What a text field and a select have in common: the slot, the label above,
// the help or the error below, the buttons at the right.
import 'dart:ui' show SemanticsRole;

import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'text.dart';

/// The slot of `MsTextInput` and `MsSelect`; use those.
class MsFieldFrame extends StatelessWidget {
  const MsFieldFrame({
    super.key,
    required this.child,
    required this.enabled,
    required this.hovered,
    required this.focused,
    this.failed = false,
    this.icon,
    this.trailingIcon,
  });

  final Widget child;
  final bool enabled;
  final bool hovered;
  final bool focused;
  final bool failed;
  final MsIconData? icon;
  final MsIconData? trailingIcon;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final slot = MsSurface(
      color: hovered || MsSurfaceScope.raisedOf(context)
          ? c.surfaceContainerHighest
          : c.surfaceContainerHigh,
      ink: c.onSurface,
      secondary: c.onSurfaceVariant,
      child: Stack(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: g.d(48)),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: g.d(16)),
              child: Row(
                spacing: g.d(12),
                children: [
                  if (icon != null) MsIcon(icon!, color: c.onSurfaceVariant),
                  Expanded(child: child),
                  if (trailingIcon != null) MsIcon(trailingIcon!, color: c.onSurfaceVariant),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: focused || failed ? g.d(4) : g.line(2),
            child: IgnorePointer(
              child: MsSurface(color: failed ? c.error : (focused ? c.primary : c.outline)),
            ),
          ),
        ],
      ),
    );
    return enabled ? slot : Opacity(opacity: .38, child: slot);
  }
}

/// [label] above a control, [help] or [error] below; for controls that do not
/// have them already (a segmented group in a form).
class MsFieldNotes extends StatelessWidget {
  const MsFieldNotes({
    super.key,
    required this.child,
    this.label,
    this.counter,
    this.help,
    this.error,
    this.stretch = true,
  });

  final Widget child;

  /// Not read: the control has its own name.
  final String? label;

  /// At the end of the label.
  final String? counter;
  final String? help;
  final String? error;

  /// The control takes the width there is.
  final bool stretch;

  @override
  Widget build(BuildContext context) {
    if (label == null && error == null && help == null) return child;
    final g = PixelScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: stretch ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
      spacing: g.d(4),
      children: [
        if (label != null)
          ExcludeSemantics(
            child: counter == null
                ? MsText(label!, role: MsTextRole.label)
                : Row(
                    spacing: g.d(8),
                    children: [
                      Expanded(child: MsText(label!, role: MsTextRole.label)),
                      MsText(counter!, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
                    ],
                  ),
          ),
        child,
        if (error != null)
          Semantics(
            role: SemanticsRole.alert,
            container: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: g.d(8),
              children: [
                MsIcon(MsIcons.warn, size: 16, color: MsTheme.colorsOf(context).error),
                Flexible(
                  child: MsText(error!, role: MsTextRole.labelS, tone: MsTextTone.error),
                ),
              ],
            ),
          )
        else if (help != null)
          MsText(help!, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
      ],
    );
  }
}
