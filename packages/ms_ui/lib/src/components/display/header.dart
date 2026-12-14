// Web hub header (.ms-header with __brand, __ver, __nav, __link, __end)
// and utility layout (.ms-stack, .ms-row, .ms-spacer).
import 'package:flutter/widgets.dart';

import '../../pixel/grid.dart';
import '../../pixel/render.dart';
import '../../pixel/text.dart';
import '../../theme.dart';
import 'common.dart';
import 'layout.dart';
import 'text.dart';

/// Web hub header (`.ms-header`): at least 64 px high on --ms-bg-2 with an
/// outline line at the bottom; brand, navigation and end group (status,
/// user, language, theme). Navigation scrolls horizontally if it does not fit.
class MsHeader extends StatelessWidget {
  const MsHeader({super.key, this.brand, this.nav = const [], this.end = const [], this.navLabel});

  /// Usually [MsHeaderBrand].
  final Widget? brand;

  /// Navigation items, usually [MsHeaderLink].
  final List<Widget> nav;

  /// Elements on the right (`.ms-header__end`), 12 px apart.
  final List<Widget> end;

  /// Navigation label for assistive technologies.
  final String? navLabel;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    return MsUnitWidth(
      child: PixelFrame(
        minHeight: 64,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        repaintKey: c,
        painter: (p, w, h) {
          p.rect(0, 0, w, h, c.bg2);
          p.rect(0, h - 2, w, 2, c.pxOutline);
        },
        child: SizedBox(
          height: g.d(64),
          child: Row(
            children: [
              if (brand != null) ...[brand!, const PixelGap(24, 0)],
              Expanded(
                child: Semantics(
                  container: true,
                  label: navLabel,
                  explicitChildNodes: true,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: g.d(4),
                      children: nav,
                    ),
                  ),
                ),
              ),
              if (end.isNotEmpty) ...[
                const PixelGap(24, 0),
                Row(mainAxisSize: MainAxisSize.min, spacing: g.d(12), children: end),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Header brand (`.ms-header__brand`): logo, name (bold 20/28) and version
/// in monospace 13/16.
class MsHeaderBrand extends StatelessWidget {
  const MsHeaderBrand({super.key, required this.name, this.logo, this.version, this.onTap});

  final String name;
  final Widget? logo;
  final String? version;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final ver = msTextStyle(
      context,
      MsTextKind.mono,
      c.text2,
      weight: 500,
    ).copyWith(size: 13, lineHeight: 16);
    return MsPressable(
      onTap: onTap,
      builder: (context, s) => Semantics(
        button: onTap != null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (logo != null) ...[logo!, const PixelGap(12, 0)],
            MsText(name, kind: MsTextKind.lg, weight: 700, maxLines: 1),
            if (version != null) ...[
              const PixelGap(12, 0),
              Semantics(
                label: version,
                child: PixelText(version!, style: ver),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Header navigation item (`.ms-header__link`): bold label 64 px high; on
/// hover --ms-panel background, the current item has a 6 px accent bar at
/// the bottom.
class MsHeaderLink extends StatelessWidget {
  const MsHeaderLink({
    super.key,
    required this.label,
    this.current = false,
    this.onTap,
    this.icon,
    this.forceHover = false,
    this.forceFocus = false,
  });

  final String label;
  final bool current;
  final VoidCallback? onTap;

  /// 16 px icon: gets its colour from [IconTheme].
  final Widget? icon;
  final bool forceHover;
  final bool forceFocus;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    return MsPressable(
      onTap: onTap,
      forceHover: forceHover,
      forceFocus: forceFocus,
      builder: (context, s) {
        final fg = (current || s.hovered) ? c.text : c.text2;
        return MergeSemantics(
          child: Semantics(
            button: true,
            selected: current,
            child: PixelFrame(
              minHeight: 64,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              centerY: true,
              repaintKey: (current, s.hovered, s.focused, c),
              painter: (p, w, h) {
                if (s.hovered) p.rect(0, 0, w, h, c.panel);
                if (current) {
                  p.rect(0, h - 8, w, 2, c.pxOutline);
                  p.rect(0, h - 6, w, 6, c.accent);
                }
                if (s.focused) p.outline(2, 2, w - 4, h - 4, c.focus);
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    IconTheme(
                      data: IconThemeData(color: fg, size: g.d(16)),
                      child: icon!,
                    ),
                    const PixelGap(8, 0),
                  ],
                  MsText.label(label, color: fg),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Column with spacing in design px (`.ms-stack`, default gap 16): children
/// stretch to the full width as in CSS.
///
/// `.ms-spacer` corresponds to [Spacer] inside an [MsRow] with `wrap: false`
/// (or a [Row]).
class MsStack extends StatelessWidget {
  const MsStack({
    super.key,
    required this.children,
    this.gap = 16,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
    this.fillLast = false,
  });

  final List<Widget> children;

  /// Distance between children in design px.
  final double gap;
  final CrossAxisAlignment crossAxisAlignment;

  /// With a height imposed by the parent (e.g. a column of [MsEqualRow])
  /// the last child stretches to the bottom: a column of panels ends at the
  /// same height as the column next to it.
  final bool fillLast;

  @override
  Widget build(BuildContext context) {
    if (fillLast) {
      return MsFillColumn(gap: gap, crossAxisAlignment: crossAxisAlignment, children: children);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: crossAxisAlignment,
      spacing: PixelScope.of(context).d(gap),
      children: children,
    );
  }
}

/// Row with spacing in design px (`.ms-row`, default gap 12), vertically
/// centred. With [wrap] (default, like `flex-wrap: wrap`) it wraps; without,
/// it is a [Row] that accepts [Spacer] and [Expanded].
class MsRow extends StatelessWidget {
  const MsRow({
    super.key,
    required this.children,
    this.gap = 12,
    this.wrap = true,
    this.end = false,
  });

  final List<Widget> children;
  final double gap;
  final bool wrap;

  /// Right-aligned, also the rows after a wrap (action buttons).
  final bool end;

  @override
  Widget build(BuildContext context) {
    final d = PixelScope.of(context).d(gap);
    if (!wrap) {
      return Row(
        spacing: d,
        mainAxisAlignment: end ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: children,
      );
    }
    return Wrap(
      spacing: d,
      runSpacing: d,
      alignment: end ? WrapAlignment.end : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }
}
