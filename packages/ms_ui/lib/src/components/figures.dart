// Figures and facts.
import 'package:flutter/widgets.dart';

import '../layout/stack.dart';
import '../shape/pixel_grid.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'text.dart';

/// A figure with its name below, and [detail] under them (a bar, a line).
class MsStat extends StatelessWidget {
  const MsStat({super.key, required this.value, required this.label, this.detail});

  final String value;
  final String label;
  final Widget? detail;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MsText(value, role: MsTextRole.headline),
        MsText(label, role: MsTextRole.label),
        if (detail != null)
          Padding(
            padding: EdgeInsets.only(top: PixelScope.of(context).d(8)),
            child: detail,
          ),
      ],
    ),
  );
}

/// Figures side by side, 48 dp apart, on more lines where they do not fit.
class MsStats extends StatelessWidget {
  const MsStats({super.key, required this.children, this.semanticLabel});

  final List<Widget> children;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final phone = MsTheme.phoneOf(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: semanticLabel,
      child: Wrap(
        spacing: g.d(phone ? 24 : 48),
        runSpacing: g.d(phone ? 20 : 24),
        children: children,
      ),
    );
  }
}

/// One line of [MsFacts]: a name and a value, as text or as [child].
@immutable
final class MsFact {
  const MsFact(this.term, this.value, {this.mono = false, this.tone = MsTextTone.primary})
    : child = null;

  const MsFact.widget(this.term, Widget this.child)
    : value = null,
      mono = false,
      tone = MsTextTone.primary;

  final String term;
  final String? value;
  final Widget? child;

  /// The value is a path or a version.
  final bool mono;
  final MsTextTone tone;
}

/// Names and values in two columns, or each value under its name where less than
/// 280 dp are there, the longest name would take more than half of the width, or
/// a word of a value would break in two beside it.
class MsFacts extends StatelessWidget {
  const MsFacts(this.facts, {super.key});

  final List<MsFact> facts;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final names = _measure(
          context,
          [for (final f in facts) f.term],
          MsTextRole.body,
          (p) => p.width,
        );
        final word = _measure(
          context,
          // a path is one word, and breaks anywhere
          [
            for (final f in facts)
              if (!f.mono) ?f.value ?? (f.child is MsText ? (f.child! as MsText).text : null),
          ],
          MsTextRole.label,
          (p) => p.minIntrinsicWidth,
        );
        final left = box.maxWidth - names - g.d(16);
        return box.maxWidth < g.d(280) || left < box.maxWidth / 2 || word > left
            ? _below(context)
            : _beside(context, bounded: box.hasBoundedWidth);
      },
    );
  }

  /// [width] of the longest of [lines].
  double _measure(
    BuildContext context,
    List<String> lines,
    MsTextRole role,
    double Function(TextPainter p) width,
  ) {
    final p = TextPainter(
      text: TextSpan(text: lines.join('\n'), style: MsTheme.textOf(context, role)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final w = width(p).ceilToDouble();
    p.dispose();
    return w;
  }

  /// [fit] where it has all the width: a longer word gets smaller.
  Widget _value(MsFact f, {bool fit = false}) =>
      f.child ??
      MsText(
        f.value!,
        role: f.mono ? MsTextRole.mono : MsTextRole.label,
        tone: f.tone,
        fitWords: fit && !f.mono,
      );

  Widget _below(BuildContext context) => MsStack(
    gap: 8,
    children: [
      for (final f in facts)
        MsStack(
          gap: 0,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MsText(f.term, tone: MsTextTone.secondary, fitWords: true),
            _value(f, fit: true),
          ],
        ),
    ],
  );

  Widget _beside(BuildContext context, {required bool bounded}) {
    final g = PixelScope.of(context);
    return Table(
      columnWidths: {
        0: const IntrinsicColumnWidth(),
        1: bounded ? const FlexColumnWidth() : const IntrinsicColumnWidth(),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      children: [
        for (final (i, f) in facts.indexed)
          TableRow(
            children: [
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : g.d(4), right: g.d(16)),
                child: MsText(f.term, tone: MsTextTone.secondary),
              ),
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : g.d(4)),
                child: _value(f),
              ),
            ],
          ),
      ],
    );
  }
}

/// Column of an [MsTable].
@immutable
final class MsTableColumn {
  const MsTableColumn(this.label, {this.width, this.flex = 1, this.end});

  final String label;

  /// In dp; without it the column takes [flex] parts of what is left.
  final double? width;
  final int flex;

  /// Against the right edge; every column but the first, without it.
  final bool? end;
}

/// Rows of cells under the names of the columns. Where it is narrower than
/// [minWidth] it scrolls sideways.
class MsTable extends StatelessWidget {
  const MsTable({
    super.key,
    required this.columns,
    required this.rows,
    this.minWidth = 0,
    this.semanticLabel,
  });

  final List<MsTableColumn> columns;
  final List<List<Widget>> rows;

  /// In dp.
  final double minWidth;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    Widget line(List<Widget> cells, {required bool head}) => ConstrainedBox(
      constraints: BoxConstraints(minHeight: g.d(head ? 0 : 48)),
      child: Row(
        children: [
          for (final (i, cell) in cells.indexed)
            () {
              final col = columns[i];
              final box = Padding(
                padding: EdgeInsets.symmetric(horizontal: g.d(16), vertical: g.d(head ? 8 : 12)),
                child: Align(
                  alignment: col.end ?? i > 0
                      ? AlignmentDirectional.centerEnd
                      : AlignmentDirectional.centerStart,
                  heightFactor: 1,
                  child: cell,
                ),
              );
              return col.width == null
                  ? Expanded(flex: col.flex, child: box)
                  : SizedBox(width: g.d(col.width!), child: box);
            }(),
        ],
      ),
    );
    final table = Semantics(
      container: true,
      explicitChildNodes: true,
      label: semanticLabel,
      child: MsStack(
        gap: 4,
        children: [
          line([
            for (final col in columns)
              MsText(col.label, role: MsTextRole.labelS, tone: MsTextTone.secondary),
          ], head: true),
          for (final r in rows)
            MsSurface(
              color: MsSurfaceScope.raisedOf(context)
                  ? c.surfaceContainerHighest
                  : c.surfaceContainer,
              child: line(r, head: false),
            ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final w = g.d(minWidth);
        if (box.hasBoundedWidth && box.maxWidth >= w) return table;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: w, child: table),
        );
      },
    );
  }
}
