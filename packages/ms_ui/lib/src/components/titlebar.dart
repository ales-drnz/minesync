// The bars at the top: of the window of the app, and of the page of the hub.
import 'dart:ui' show SemanticsRole;

import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import '../tokens.g.dart';
import 'pressable.dart';
import 'text.dart';

/// Where the buttons of the window are.
enum MsTitlebarOs { windows, linux, mac }

/// The title bar of the app, 56 dp high: logo, [title], [version], where one is
/// ([crumbs]), [end] and the buttons of the window. Only the look: [dragArea]
/// fills the empty space.
class MsTitlebar extends StatelessWidget {
  const MsTitlebar({
    super.key,
    required this.os,
    required this.title,
    required this.minimizeLabel,
    required this.maximizeLabel,
    required this.closeLabel,
    this.version,
    this.crumbs = const [],
    this.end = const [],
    this.maximized = false,
    this.onMinimize,
    this.onMaximize,
    this.onClose,
    this.dragArea,
    this.forcedHover,
  });

  final MsTitlebarOs os;
  final String title;
  final String? version;

  /// The last one is the current place.
  final List<String> crumbs;
  final List<Widget> end;
  final bool maximized;
  final VoidCallback? onMinimize;
  final VoidCallback? onMaximize;
  final VoidCallback? onClose;
  final String minimizeLabel;
  final String maximizeLabel;
  final String closeLabel;
  final Widget? dragArea;

  /// Pointer on a button, for galleries: 0 minimise, 1 maximise, 2 close.
  final int? forcedHover;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final mac = os == MsTitlebarOs.mac;
    final phone = MsTheme.phoneOf(context);
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: g.d(mac ? 0 : 4),
      children: [
        for (final i in mac ? const [2, 0, 1] : const [0, 1, 2]) _button(context, i, c),
      ],
    );
    return ColoredBox(
      color: c.surfaceContainer,
      child: SizedBox(
        height: g.d(56),
        child: Padding(
          padding: EdgeInsets.only(left: g.d(mac ? 8 : 20), right: g.d(mac ? 20 : 8)),
          child: Row(
            spacing: g.d(12),
            children: [
              if (mac) buttons,
              Semantics(
                header: true,
                label: [title, ?version].join(' '),
                excludeSemantics: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: g.d(12),
                  children: [
                    const MsLogo(size: 32),
                    MsText(title, role: MsTextRole.titleS, maxLines: 1),
                    if (version != null && !phone)
                      MsText(
                        version!,
                        role: MsTextRole.bodyS,
                        color: c.onSurfaceVariant,
                        maxLines: 1,
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    dragArea ?? const SizedBox.expand(),
                    if (crumbs.isNotEmpty)
                      IgnorePointer(
                        child: Semantics(
                          label: crumbs.join(', '),
                          excludeSemantics: true,
                          child: Row(
                            spacing: g.d(4),
                            children: [
                              for (final (i, s) in crumbs.indexed) ...[
                                if (i > 0)
                                  MsIcon(MsIcons.chev, size: 16, color: c.onSurfaceVariant),
                                Flexible(
                                  child: MsText(
                                    s,
                                    role: MsTextRole.bodyS,
                                    maxLines: 1,
                                    strong: i == crumbs.length - 1,
                                    color: i == crumbs.length - 1
                                        ? c.onSurface
                                        : c.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              ...end,
              if (!mac) buttons,
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(BuildContext context, int i, MsColors c) {
    final g = PixelScope.of(context);
    final (label, press, icon) = switch (i) {
      0 => (minimizeLabel, onMinimize, MsIcons.min),
      1 => (maximizeLabel, onMaximize, maximized ? MsIcons.restore : MsIcons.max),
      _ => (closeLabel, onClose, MsIcons.close),
    };
    return MergeSemantics(
      child: Semantics(
        button: true,
        label: label,
        enabled: press != null,
        child: MsPressable(
          enabled: press != null,
          onPressed: press,
          forced: forcedHover == i ? MsStates.hover : null,
          builder: (context, s) {
            final red = i == 2 && s.hovered;
            return MsSurface(
              corners: MsCorners.all(s.pressed ? 1 : (s.hovered ? 3 : 2)),
              color: red ? c.error : null,
              ink: red ? c.onError : c.onSurface,
              overlay: red && !s.pressed ? 0 : s.overlay,
              focused: s.focused,
              // the shape behind would cover nothing without a surface
              focusColor: c.onSurface,
              child: SizedBox.square(
                dimension: g.d(40),
                child: Center(child: MsIcon(icon)),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The top of the page of the hub: logo, [name] of the hub, [version], [nav]
/// (an `MsTabs`) and [end]. On a phone the navigation is in an `MsNavBar`: leave
/// [nav] and what does not fit out.
class MsHeader extends StatelessWidget {
  const MsHeader({
    super.key,
    required this.name,
    this.version,
    this.nav,
    this.end = const [],
    this.onHome,
    this.homeLabel,
  });

  final String name;
  final String? version;
  final Widget? nav;
  final List<Widget> end;

  /// Pressing the logo and the name goes to the first page.
  final VoidCallback? onHome;

  /// What a screen reader says for [onHome]; [name] without it.
  final String? homeLabel;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final phone = MsTheme.phoneOf(context);
    final gap = g.d(phone ? 8 : 16);
    final brand = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: gap,
      children: [
        const MsLogo(size: 32),
        Flexible(child: MsText(name, role: MsTextRole.titleS, maxLines: 1)),
      ],
    );
    return Semantics(
      role: SemanticsRole.none,
      container: true,
      explicitChildNodes: true,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: g.d(phone ? 16 : 32),
          vertical: g.d(phone ? 12 : 16),
        ),
        child: Row(
          spacing: gap,
          children: [
            Flexible(
              flex: phone ? 1 : 0,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                heightFactor: 1,
                child: onHome == null
                    ? brand
                    : MergeSemantics(
                        child: Semantics(
                          link: true,
                          label: homeLabel ?? name,
                          child: MsPressable(
                            onPressed: onHome,
                            builder: (context, s) => ExcludeSemantics(
                              child: MsSurface(
                                corners: const MsCorners.all(2),
                                color: s.focused ? c.surface : null,
                                focused: s.focused,
                                child: brand,
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            if (version != null && !phone)
              MsText(version!, role: MsTextRole.bodyS, tone: MsTextTone.secondary, maxLines: 1),
            // on a phone without places the name has all the room
            if (!phone || nav != null)
              Expanded(
                child: nav == null
                    ? const SizedBox.shrink()
                    : Align(alignment: AlignmentDirectional.centerStart, child: nav),
              ),
            ...end,
          ],
        ),
      ),
    );
  }
}

/// Whether the hub answers: an icon with "42 ms", or the warning.
class MsConnection extends StatelessWidget {
  const MsConnection({super.key, required this.label, required this.online});

  final String label;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: PixelScope.of(context).d(8),
      children: [
        MsIcon(online ? MsIcons.signal : MsIcons.warn, size: 16, color: online ? c.free : c.stale),
        Flexible(
          child: MsText(
            label,
            role: MsTextRole.labelS,
            color: online ? c.onSurfaceVariant : c.stale,
            maxLines: 1,
          ),
        ),
      ],
    );
  }
}
