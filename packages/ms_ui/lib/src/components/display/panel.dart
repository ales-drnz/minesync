// Containers of ms.css: .ms-panel (+ --raised, __head, __body, __foot),
// .ms-slot (+ --sq) and .ms-card (+ --add, --static, selected).
import 'package:flutter/widgets.dart';

import '../../pixel/grid.dart';
import '../../pixel/render.dart';
import '../../theme.dart';
import '../../tokens.g.dart';
import 'common.dart';
import 'layout.dart';
import 'text.dart';

/// Inner spacing of a panel's body.
enum MsPanelPadding {
  /// `.ms-panel__body`: 16 px.
  normal,

  /// `.ms-panel__body--tight`: 12 px.
  tight,

  /// None (the content manages its own margins).
  none,
}

/// Raised panel (`.ms-panel`): --ms-panel face, 2 px bevel and outline with
/// bevelled corners. [raised] no longer changes the look: all panels have
/// the same border, without different shadows.
///
/// Fills the available width (it is a block), rounded to the unit.
/// If the parent imposes a minimum height (a column of [MsEqualRow]) it
/// fills it: the body stays on top and the footer goes on the bottom edge.
/// With free or only bounded height (dialogs) it follows the content.
class MsPanel extends StatelessWidget {
  const MsPanel({
    super.key,
    this.title,
    this.plainTitle = false,
    this.actions = const [],
    this.head,
    this.child,
    this.padding = MsPanelPadding.normal,
    this.foot = const [],
    this.raised = false,
    this.fillBody = false,
    this.semanticLabel,
  });

  /// Head title (`.ms-panel__title`); without title or [head] there is no
  /// head.
  final String? title;

  /// Title without the accent square (`.ms-panel__title--plain`).
  final bool plainTitle;

  /// Actions on the right of the head (`.ms-panel__actions`).
  final List<Widget> actions;

  /// Custom head instead of the one with [title].
  final Widget? head;

  /// Panel body.
  final Widget? child;
  final MsPanelPadding padding;

  /// Footer buttons (`.ms-panel__foot`, right-aligned).
  final List<Widget> foot;
  final bool raised;

  /// With an imposed height (e.g. a column as tall as the window) the body
  /// takes all the height between head and footer: inside, a scrolling box
  /// ([MsList.fill], [MsSlot.fill]) reaches the bottom with the same margin
  /// as the sides.
  final bool fillBody;

  /// Region label for assistive technologies (default: the
  /// title).
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final pad = switch (padding) {
      MsPanelPadding.normal => 16.0,
      MsPanelPadding.tight => 12.0,
      MsPanelPadding.none => 0.0,
    };
    final headWidget =
        head ??
        (title == null ? null : MsPanelHead(title: title!, plain: plainTitle, actions: actions));
    final label = semanticLabel ?? title;
    final g = PixelScope.of(context);
    // without margin the content (flush list rows) still sits inside the
    // 2 px bevel: light on the left, dark on the right and bottom stay
    // continuous instead of being covered row by row
    final inset = padding == MsPanelPadding.none
        ? EdgeInsets.fromLTRB(g.d(2), 0, g.d(2), g.d(2))
        : EdgeInsets.all(g.d(pad));
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: label,
      child: MsUnitWidth(
        child: PixelFrame(
          // the bevel shadow is drawn outside the measure (the drawing is
          // not clipped): the face is as wide as that of flat panels next
          // to and below it, and the borders stay aligned
          outset: const EdgeInsets.all(2),
          fillHeight: true,
          repaintKey: (raised, c),
          painter: (p, w, h) {
            p.ring(0, 0, w, h, c.pxOutline);
            p.rect(0, 0, w, h, c.panel);
            p.bevel(w, h, c.pxLight, c.pxShadow);
          },
          child: fillBody
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ?headWidget,
                    Expanded(
                      child: Padding(padding: inset, child: child),
                    ),
                    if (foot.isNotEmpty) MsPanelFoot(children: foot),
                  ],
                )
              : MsFillColumn(
                  // only the footer goes to the bottom; without footer the body stays on top
                  fill: foot.isEmpty ? MsFill.none : MsFill.pushLast,
                  children: [
                    ?headWidget,
                    if (child != null) Padding(padding: inset, child: child),
                    if (foot.isNotEmpty) MsPanelFoot(children: foot),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Panel head (`.ms-panel__head`): always 40 px high (the actions, pills
/// and small buttons, are centred without stretching it), --ms-panel-hi
/// face with light at the top left and shadow on the right and bottom.
class MsPanelHead extends StatelessWidget {
  const MsPanelHead({
    super.key,
    required this.title,
    this.plain = false,
    this.actions = const [],
    this.leading,
  });

  final String title;
  final bool plain;
  final List<Widget> actions;

  /// Element before the title (e.g. an icon).
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    return SizedBox(
      height: PixelScope.of(context).d(40),
      child: PixelFrame(
        minHeight: 40,
        // same margins as the body (16): title, status and head buttons
        // sit on the same verticals as the content below
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        centerY: true,
        fillHeight: true,
        repaintKey: c,
        painter: (p, w, h) {
          p.rect(0, 0, w, h, c.panelHi);
          p.rect(0, h - 2, w, 2, c.pxShadow);
          p.rect(w - 2, 0, 2, h, c.pxShadow);
          p.rect(0, 0, w, 2, c.pxLight);
          p.rect(0, 0, 2, h, c.pxLight);
        },
        child: Row(
          children: [
            if (leading != null) ...[MsCompact(child: leading!), const PixelGap(10, 0)],
            if (!plain) ...[
              PixelBox(
                width: 10,
                height: 10,
                repaintKey: c,
                painter: (p, w, h) => p.accentSquare(0, 0, c.accent, c.accentLo),
              ),
              const PixelGap(8, 0),
            ],
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                heightFactor: 1,
                child: Semantics(header: true, child: MsText.label(title)),
              ),
            ),
            if (actions.isNotEmpty) ...[
              const PixelGap(12, 0),
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const PixelGap(8, 0),
                MsCompact(child: actions[i]),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Panel or dialog footer (`.ms-panel__foot`): shadow hairline on top and
/// right-aligned actions, wrapping if they do not fit. The 2 px hairline
/// sits inside the top margin (14): 12 px are visible above and below the
/// actions.
class MsPanelFoot extends StatelessWidget {
  const MsPanelFoot({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    return PixelFrame(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      repaintKey: c,
      painter: (p, w, h) => p.rect(0, 0, w, 2, c.pxShadow),
      child: Align(
        alignment: Alignment.centerRight,
        heightFactor: 1,
        child: Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: g.d(12),
          runSpacing: g.d(12),
          children: children,
        ),
      ),
    );
  }
}

/// Inset slot (`.ms-slot`): inverted light and shadow, 12 px padding.
/// [square] is the 56 px square slot (`.ms-slot--sq`) that hosts a centred
/// 48×48 content (texture, icon).
class MsSlot extends StatelessWidget {
  const MsSlot({
    super.key,
    required this.child,
    this.square = false,
    this.padding,
    this.fill = false,
  }) : _side = 56;

  /// Square slot of side [side] px: the content gets a box of
  /// [side] − 8 px per side. Without [side] it takes the fixed width of the
  /// enclosing box (e.g. `SizedBox(width: 44)`), otherwise 56:
  /// it always stays a square.
  const MsSlot.square({super.key, required this.child, double? side})
    : _side = side,
      square = true,
      padding = null,
      fill = false;

  /// With an imposed height it fills it entirely and the content scrolls inside.
  final bool fill;

  final Widget child;
  final bool square;

  final double? _side;

  /// Padding in design px (default 12, square 4).
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    if (square && _side == null) {
      return LayoutBuilder(
        builder: (context, box) => _frame(
          context,
          box.hasTightWidth && box.maxWidth.isFinite ? box.maxWidth / g.d(1) : 56,
        ),
      );
    }
    return _frame(context, _side ?? 56);
  }

  Widget _frame(BuildContext context, double side) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    return PixelFrame(
      padding: padding ?? EdgeInsets.all(square ? 4 : 12),
      fillHeight: fill,
      minWidth: square ? side : 0,
      minHeight: square ? side : 0,
      centerX: square,
      centerY: square,
      repaintKey: c,
      painter: (p, w, h) {
        p.rect(0, 0, w, h, c.inset);
        p.bevel(w, h, c.pxLight, c.pxShadow, inverted: true);
      },
      child: square
          ? SizedBox.square(
              dimension: g.d(side - 8),
              child: Center(child: child),
            )
          : fill
          ? SingleChildScrollView(child: child)
          : child,
    );
  }
}

/// Card variant.
enum MsCardKind {
  /// Clickable card (`.ms-card`): extruded block with a 4 px side, rises by
  /// 2 px on hover and sinks when pressed.
  normal,

  /// Static card (`.ms-card--static`): same look, no reaction.
  static,

  /// "Add" card (`.ms-card--add`): inner dashes, centred content, at least
  /// 120 px high.
  add,
}

/// Card (`.ms-card`). Fills the available width.
///
/// The `force*` states reproduce `.is-hover`, `.is-pressed` and the focus
/// for mockups and goldens.
class MsCard extends StatelessWidget {
  const MsCard({
    super.key,
    required this.child,
    this.onTap,
    this.selected = false,
    this.kind = MsCardKind.normal,
    this.semanticLabel,
    this.forceHover = false,
    this.forcePressed = false,
    this.forceFocus = false,
  }) : addLabel = null,
       addIcon = null;

  /// "Add" card with optional icon and bold label.
  const MsCard.add({
    super.key,
    required String label,
    Widget? icon,
    this.onTap,
    this.semanticLabel,
    this.forceHover = false,
    this.forcePressed = false,
    this.forceFocus = false,
  }) : child = null,
       addLabel = label,
       addIcon = icon,
       selected = false,
       kind = MsCardKind.add;

  final Widget? child;
  final VoidCallback? onTap;

  /// Current card (`.is-selected`, `aria-current`): outline and side in
  /// --ms-accent.
  final bool selected;
  final MsCardKind kind;
  final String? semanticLabel;
  final String? addLabel;
  final Widget? addIcon;
  final bool forceHover;
  final bool forcePressed;
  final bool forceFocus;

  @override
  Widget build(BuildContext context) {
    final interactive = kind != MsCardKind.static;
    return MsUnitWidth(
      child: MsPressable(
        onTap: interactive ? onTap : null,
        forceHover: interactive && forceHover,
        forcePressed: interactive && forcePressed,
        forceFocus: forceFocus,
        builder: (context, s) {
          final inner = kind == MsCardKind.add ? _addFrame(context, s) : _frame(context, s);
          return MergeSemantics(
            child: Semantics(
              button: interactive && onTap != null,
              selected: selected,
              label: semanticLabel ?? addLabel,
              child: inner,
            ),
          );
        },
      ),
    );
  }

  Widget _frame(BuildContext context, MsPressState s) {
    final c = MsTheme.colorsOf(context);
    final hover = kind == MsCardKind.normal && s.hovered;
    final pressed = kind == MsCardKind.normal && s.pressed;
    final target = pressed ? 2.0 : (hover ? -2.0 : 0.0);
    final face = hover ? c.panelHi : c.panel;
    final edge = selected ? c.accent : c.pxOutline;
    final side = selected ? c.accentLo : c.pxShadow;
    return MsPixelShift(
      target: target,
      duration: MsDuration.d2,
      builder: (context, shift) => PixelFrame(
        padding: const EdgeInsets.all(16),
        outset: const EdgeInsets.fromLTRB(2, 2, 2, 6),
        // in a row of equal-height cards it fills the height
        fillHeight: true,
        childShiftPhys: shift,
        repaintKey: (shift, face, edge, s.focused, c),
        painter: (p0, w, h) {
          final p = p0.shiftPhys(0, shift);
          // 4 px bottom side with outline and bevelled corners
          p.rect(0, h, w, 4, side);
          p.rect(-2, h, 2, 4, edge);
          p.rect(w, h, 2, 4, edge);
          p.rect(0, h + 4, w, 2, edge);
          p.ring(0, 0, w, h, edge);
          p.rect(0, 0, w, h, face);
          p.bevel(w, h, c.pxLight, c.pxShadow);
          if (s.focused) p.outline(-2, -2, w + 4, h + 4, c.focus);
        },
        child: child,
      ),
    );
  }

  Widget _addFrame(BuildContext context, MsPressState s) {
    final c = MsTheme.colorsOf(context);
    final hover = s.hovered;
    final fg = hover ? c.text : c.text2;
    final g = PixelScope.of(context);
    return PixelFrame(
      padding: const EdgeInsets.all(16),
      outset: const EdgeInsets.fromLTRB(2, 2, 2, 6),
      minHeight: 120,
      // in a row of equal-height cards it reaches the bottom like its neighbours
      fillHeight: true,
      centerX: true,
      centerY: true,
      repaintKey: (hover, s.focused, c),
      painter: (p, w, h) {
        if (hover) p.rect(0, 0, w, h, c.panel);
        p.dashedOutline(2, 2, w - 4, h - 4, c.text3);
        if (s.focused) p.outline(-2, -2, w + 4, h + 4, c.focus);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (addIcon != null) ...[
            IconTheme(
              data: IconThemeData(color: fg, size: g.d(16)),
              child: addIcon!,
            ),
            const PixelGap(12, 0),
          ],
          MsText.label(addLabel ?? '', color: fg),
        ],
      ),
    );
  }
}
