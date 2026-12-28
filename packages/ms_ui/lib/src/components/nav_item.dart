// Navigation: the side of the app, the sections of settings, the bottom bar.
import 'dart:ui' show SemanticsRole;

import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../layout/split_row.dart';
import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'pressable.dart';
import 'text.dart';

/// A place to go: [icon] and [label], or a [leading] tile of 32 with a
/// [subtitle].
///
/// It has no surface until it is hovered or [current]. In a bottom bar
/// ([MsNavBar]) the icon is above the label.
class MsNavItem extends StatelessWidget {
  const MsNavItem({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.leading,
    this.subtitle,
    this.trailing,
    this.current = false,
    this.semanticLabel,
    this.focusNode,
    this.forcedStates,
  }) : assert(icon == null || leading == null, 'an icon or a tile');

  final String label;
  final VoidCallback? onPressed;
  final MsIconData? icon;
  final Widget? leading;

  /// Second line: the state of a server.
  final String? subtitle;

  /// At the right: the icon of the state, a figure. Below the label where it
  /// would break one of its words.
  final Widget? trailing;
  final bool current;

  /// Read instead of the label and the subtitle.
  final String? semanticLabel;
  final FocusNode? focusNode;
  final MsStates? forcedStates;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final bar = _BarScope.of(context);
    final ink = current ? c.onSecondaryContainer : c.onSurfaceVariant;
    final label = Text(
      this.label,
      maxLines: bar ? 1 : (leading == null ? 2 : 1),
      overflow: TextOverflow.ellipsis,
      textAlign: bar ? TextAlign.center : TextAlign.start,
      style: MsTheme.textOf(context, bar ? MsTextRole.labelS : MsTextRole.label, color: ink),
    );
    Widget beside(Widget names) => leading != null || trailing == null
        ? names
        : MsSplitRow(start: names, end: trailing!, minStart: null, gap: 12, runGap: 0);
    final Widget content = bar
        ? Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            spacing: g.d(4),
            children: [if (icon != null) MsIcon(icon!), ?leading, label],
          )
        : Row(
            spacing: g.d(12),
            children: [
              if (icon != null) MsIcon(icon!),
              ?leading,
              Expanded(
                child: beside(
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      label,
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: MsTheme.textOf(context, MsTextRole.bodyS, color: ink),
                        ),
                    ],
                  ),
                ),
              ),
              if (leading != null) ?trailing,
            ],
          );
    final item = MergeSemantics(
      child: Semantics(
        button: true,
        selected: current,
        enabled: onPressed != null,
        label: semanticLabel ?? [this.label, ?subtitle].join(', '),
        child: MsPressable(
          enabled: onPressed != null,
          onPressed: onPressed,
          focusNode: focusNode,
          forced: forcedStates,
          builder: (context, s) => ExcludeSemantics(
            child: MsSurface(
              corners: MsCorners.all(
                current ? 3 : (s.pressed ? 1 : (s.hovered || s.focused ? 2 : 0)),
              ),
              color: current ? c.secondaryContainer : (s.focused ? c.surfaceContainerHigh : null),
              ink: ink,
              overlay: s.overlay,
              focused: s.focused,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: g.d(bar ? 64 : 48)),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: g.d(bar ? 8 : 12), vertical: g.d(8)),
                  child: content,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return onPressed == null ? Opacity(opacity: .38, child: item) : item;
  }
}

/// Name of a group of [MsNavItem]s.
class MsNavHeading extends StatelessWidget {
  const MsNavHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(g.d(12), g.d(16), g.d(12), g.d(4)),
      child: Semantics(
        header: true,
        child: MsText(text, role: MsTextRole.labelS, tone: MsTextTone.secondary),
      ),
    );
  }
}

/// A column of [MsNavItem]s, 4 dp apart, named for screen readers.
class MsNavColumn extends StatelessWidget {
  const MsNavColumn({super.key, required this.semanticLabel, required this.children});

  final String semanticLabel;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Semantics(
    role: SemanticsRole.navigation,
    label: semanticLabel,
    container: true,
    explicitChildNodes: true,
    child: FocusTraversalGroup(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PixelScope.of(context).d(4),
        children: children,
      ),
    ),
  );
}

/// The bar at the bottom of a phone: [MsNavItem]s of the same width.
class MsNavBar extends StatelessWidget {
  const MsNavBar({super.key, required this.semanticLabel, required this.children});

  final String semanticLabel;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return Semantics(
      role: SemanticsRole.navigation,
      label: semanticLabel,
      container: true,
      explicitChildNodes: true,
      child: ColoredBox(
        color: MsTheme.colorsOf(context).surfaceContainerHigh,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.all(g.d(8)),
            child: _BarScope(
              child: Row(
                spacing: g.d(4),
                children: [for (final c in children) Expanded(child: c)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BarScope extends InheritedWidget {
  const _BarScope({required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BarScope>() != null;

  @override
  bool updateShouldNotify(_BarScope old) => false;
}
