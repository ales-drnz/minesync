// Lists of ms.css: .ms-list (+ --flat) with .ms-list__row rows (normal,
// hover, focus, selected, disabled) and .ms-table.
import 'package:flutter/widgets.dart';

import '../../pixel/grid.dart';
import '../../pixel/render.dart';
import '../../theme.dart';
import 'badge.dart';
import 'common.dart';
import 'text.dart';

/// Inset list (`.ms-list`): --ms-inset background, inverted bevel,
/// outline, padding 4 and rows 2 px apart. [flat] removes background,
/// frame and padding (`.ms-list--flat`); [gap] changes the distance between
/// rows (design px).
class MsList extends StatelessWidget {
  const MsList({
    super.key,
    required this.children,
    this.flat = false,
    this.gap = 2,
    this.semanticLabel,
    this.fill = false,
  });

  /// With a height imposed it fills it entirely and the rows scroll inside.
  final bool fill;

  final List<Widget> children;
  final bool flat;
  final double gap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: g.d(gap),
      children: children,
    );
    final body = flat
        ? column
        : MsUnitWidth(
            child: PixelFrame(
              padding: const EdgeInsets.all(4),
              outset: const EdgeInsets.all(2),
              fillHeight: fill,
              repaintKey: c,
              painter: (p, w, h) {
                p.ring(0, 0, w, h, c.pxOutline);
                p.rect(0, 0, w, h, c.inset);
                p.bevel(w, h, c.pxLight, c.pxShadow, inverted: true);
              },
              child: fill ? SingleChildScrollView(child: column) : column,
            ),
          );
    return Semantics(container: true, explicitChildNodes: true, label: semanticLabel, child: body);
  }
}

/// List row (`.ms-list__row`): at least 48 px high, leading element
/// ([lead]), title and secondary line ([meta]), tail ([trail]) and time
/// ([time], in monospace). With [onTap] the whole row is clickable.
class MsListRow extends StatelessWidget {
  const MsListRow({
    super.key,
    this.title,
    this.titleSpans,
    this.meta,
    this.metaChild,
    this.lead,
    this.trail,
    this.time,
    this.titleMaxLines,
    this.selected = false,
    this.enabled = true,
    this.onTap,
    this.semanticLabel,
    this.forceHover = false,
    this.forceFocus = false,
  }) : assert(title != null || titleSpans != null, 'a title is required');

  /// Title (bold, one line with ellipsis).
  final String? title;

  /// Title with bold parts (feed rows: "**alice** ha preso il
  /// lock"), weight 400 and bold 700.
  final List<MsSpan>? titleSpans;
  final String? meta;

  /// Secondary line as a widget (e.g. coloured name and data), instead of
  /// [meta].
  final Widget? metaChild;
  final Widget? lead;
  final Widget? trail;
  final String? time;

  /// Title lines before the ellipsis; null (normally) = wraps as much as
  /// needed, so in narrow columns no title is cut off.
  final int? titleMaxLines;

  /// Selected row: --ms-sel background and 6 px accent bar on the left.
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool forceHover;
  final bool forceFocus;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    return MsPressable(
      onTap: onTap,
      enabled: enabled,
      forceHover: forceHover,
      forceFocus: forceFocus,
      builder: (context, s) {
        final hover = s.hovered && enabled && !selected;
        final bg = selected ? c.sel : (hover ? c.panelHi : c.panel);
        final fg = !enabled ? c.text3 : (selected ? c.selText : c.text);
        final metaFg = !enabled ? c.text3 : (selected ? c.selText : c.text2);
        final titleWidget = titleSpans != null
            ? MsText.rich(titleSpans!, color: fg, maxLines: titleMaxLines)
            : MsText(title!, color: fg, weight: 600, maxLines: titleMaxLines);
        return MergeSemantics(
          child: Semantics(
            button: onTap != null,
            selected: selected,
            enabled: enabled,
            label: semanticLabel,
            child: PixelFrame(
              minHeight: 48,
              // the 2 px shadow hairline sits inside the bottom margin (10):
              // 8 px are visible above and below the content
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              centerY: true,
              repaintKey: (bg, selected, s.focused, c),
              painter: (p, w, h) {
                p.rect(0, 0, w, h, bg);
                p.rect(0, h - 2, w, 2, c.pxShadow);
                if (selected && enabled) p.rect(0, 0, 6, h - 2, c.accent);
                if (s.focused) p.outline(4, 4, w - 8, h - 8, c.focus);
              },
              child: Row(
                children: [
                  if (lead != null) ...[
                    // a bare icon is 24 high as in MsSettingRow; avatars and
                    // tiers have their own size
                    IconTheme(
                      data: IconThemeData(color: metaFg, size: PixelScope.of(context).d(24)),
                      child: lead!,
                    ),
                    const PixelGap(16, 0),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleWidget,
                        if (metaChild != null)
                          Padding(padding: const EdgeInsets.only(top: 2), child: metaChild)
                        else if (meta != null)
                          // more data: flat labels instead of the dot
                          // separators; in narrow rows they wrap, so
                          // none is cut off or disappears
                          meta!.contains(' · ')
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: MsMeta.split(meta!, color: metaFg),
                                )
                              : MsText.small(meta!, color: metaFg),
                      ],
                    ),
                  ),
                  if (trail != null || time != null) const PixelGap(16, 0),
                  ?trail,
                  if (trail != null && time != null) const PixelGap(8, 0),
                  if (time != null)
                    MsText(
                      time!,
                      kind: MsTextKind.mono,
                      weight: 500,
                      color: !enabled ? c.text3 : c.text2,
                      maxLines: 1,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Column of [MsTable].
@immutable
class MsTableColumn {
  const MsTableColumn(this.label, {this.width, this.flex, this.end = false});

  /// Header (bold 14, --ms-text-2).
  final String label;

  /// Fixed width in design px.
  final double? width;

  /// Share of the free space; without [width] or [flex] the column takes
  /// the content's width.
  final double? flex;

  /// Right-aligns (numbers).
  final bool end;
}

/// Simple table (`.ms-table`): headers as pixel labels, 14/20 cells with
/// 10×12 padding and rows separated by a 2 px shadow line. On phones it goes
/// inside [MsScrollX].
class MsTable extends StatelessWidget {
  const MsTable({super.key, required this.columns, required this.rows, this.semanticLabel});

  final List<MsTableColumn> columns;

  /// Rows of cells; each row has one cell per column. For text use
  /// [MsText.small] or [MsText] with `kind: MsTextKind.small`.
  final List<List<Widget>> rows;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final line = MsBottomLine(c.pxShadow, g);
    Widget cell(Widget child, MsTableColumn col, {required bool head}) => Padding(
      padding: EdgeInsets.symmetric(horizontal: g.d(12), vertical: g.d(head ? 8 : 10)),
      child: Align(
        alignment: col.end ? Alignment.centerRight : Alignment.centerLeft,
        widthFactor: 1,
        child: child,
      ),
    );
    return Semantics(
      container: true,
      label: semanticLabel,
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: {
          for (var i = 0; i < columns.length; i++)
            i: switch (columns[i]) {
              MsTableColumn(width: final w?) => FixedColumnWidth(g.d(w)),
              MsTableColumn(flex: final f?) => FlexColumnWidth(f),
              _ => const IntrinsicColumnWidth(),
            },
        },
        children: [
          TableRow(
            decoration: line,
            children: [
              for (final col in columns)
                cell(
                  Semantics(
                    header: true,
                    child: MsText(
                      col.label,
                      kind: MsTextKind.labelSmall,
                      tone: MsTextTone.secondary,
                      maxLines: 1,
                    ),
                  ),
                  col,
                  head: true,
                ),
            ],
          ),
          for (final r in rows)
            TableRow(
              decoration: line,
              children: [
                for (var i = 0; i < columns.length; i++)
                  cell(i < r.length ? r[i] : const SizedBox.shrink(), columns[i], head: false),
              ],
            ),
        ],
      ),
    );
  }
}

/// Horizontally scrollable content (`.ms-scroll-x`), for tables and wide
/// rows on narrow screens.
class MsScrollX extends StatelessWidget {
  const MsScrollX({super.key, required this.child, this.controller});

  final Widget child;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) =>
      SingleChildScrollView(scrollDirection: Axis.horizontal, controller: controller, child: child);
}
