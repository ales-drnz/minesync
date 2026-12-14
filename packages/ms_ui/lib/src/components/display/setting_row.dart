// Rows with an icon as in system apps: icon centred on title and
// description, control all the way to the right (MsIconRow); setting rows
// (MsSettingRow) add the current value and MsSettingList separates them
// with a divider.
import 'package:flutter/widgets.dart';

import '../../pixel/grid.dart';
import '../../pixel/render.dart';
import '../../icons/icons.g.dart';
import '../../icons/ms_icon.dart';
import '../../theme.dart';
import 'text.dart';

/// Width (design px) under which [MsIconRow] and [MsSettingRow] put the
/// control below the text.
const double _narrow = 520;

/// Row with an icon vertically centred on a block of title and
/// description, and an optional control on the right.
///
/// For lists of requirements, features or steps, for status cards and as
/// the base of [MsSettingRow]. It has no margins of its own: the container
/// (list, panel) gives them.
///
/// - [icon] sits in a column [iconSize] wide (default 24) and takes colour
///   ([tone], default the secondary text) and size from [IconTheme].
/// - [title] is bold with line height 20; [titleTrail] (pills, data) sits
///   next to it in a wrapping row, distance 8, inside [MsCompact] (24-high
///   pills).
/// - [description] is small, secondary, with line height 18, right below
///   the title.
/// - [control] sits on the right, 24 px from the text.
///
/// Under 520 px of width the icon stays centred on the text alone and the
/// control goes below, indented by icon plus gap (iconSize + 16), 10 px
/// lower. No text is truncated: everything wraps.
class MsIconRow extends StatelessWidget {
  const MsIconRow({
    super.key,
    required this.icon,
    required this.title,
    this.tone,
    this.iconSize = 24,
    this.titleTrail = const [],
    this.description,
    this.control,
  });

  final Widget icon;

  /// Icon colour; default the secondary text.
  final MsTextTone? tone;

  /// Icon side and width of its column, in design px.
  final double iconSize;

  final String title;

  /// Elements next to the title (pills, data), compact.
  final List<Widget> titleTrail;

  final String? description;

  /// Control on the right (switch, button).
  final Widget? control;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    return _IconRowLayout(
      icon: icon,
      iconColor: tone == null ? c.text2 : msToneColor(c, tone!),
      iconSize: iconSize,
      text: _titleBlock(context, title, description, titleTrail),
      control: control,
    );
  }
}

/// Title and description with tight line height (20 and 18), no space
/// between them; [trail] next to the title in a wrapping row.
Widget _titleBlock(
  BuildContext context,
  String title,
  String? description,
  List<Widget> trail, {
  Widget? below,
}) {
  final g = PixelScope.of(context);
  final titleText = MsText(title, weight: 700, lineHeight: 20);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (trail.isEmpty)
        titleText
      else
        MsCompact(
          child: Wrap(
            spacing: g.d(8),
            runSpacing: g.d(4),
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [titleText, ...trail],
          ),
        ),
      if (description != null)
        MsText.small(description, tone: MsTextTone.secondary, lineHeight: 18),
      if (below != null) ...[const PixelGap(0, 4), below],
    ],
  );
}

/// Common layout of [MsIconRow] and [MsSettingRow].
class _IconRowLayout extends StatelessWidget {
  const _IconRowLayout({
    required this.icon,
    required this.iconColor,
    required this.iconSize,
    required this.text,
    required this.control,
    this.indent = false,
  });

  final Widget? icon;
  final Color iconColor;
  final double iconSize;
  final Widget text;
  final Widget? control;

  /// Empty icon column (row that continues the previous one).
  final bool indent;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final hasLead = icon != null || indent;
    final lead = hasLead
        ? [
            SizedBox(
              width: g.d(iconSize),
              child: icon == null
                  ? null
                  : IconTheme(
                      data: IconThemeData(color: iconColor, size: g.d(iconSize)),
                      child: icon!,
                    ),
            ),
            SizedBox(width: g.d(16)),
          ]
        : const <Widget>[];
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < g.d(_narrow)) {
          // narrow: the icon stays centred on the text, the control goes
          // below, indented under the text
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ...lead,
                  Expanded(child: text),
                ],
              ),
              if (control != null)
                Padding(
                  padding: EdgeInsets.only(left: hasLead ? g.d(iconSize + 16) : 0, top: g.d(10)),
                  child: control,
                ),
            ],
          );
        }
        // the value of a setting row can take all the space
        // except the 40 % left to the text
        final textMin = box.maxWidth * .4;
        final leadW = hasLead ? g.d(iconSize + 16) : 0.0;
        final controlMax = (box.maxWidth - leadW - g.d(24) - textMin).clamp(0.0, box.maxWidth);
        return Row(
          children: [
            ...lead,
            Expanded(child: text),
            if (control != null) ...[
              SizedBox(width: g.d(24)),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: controlMax),
                child: control,
              ),
            ],
          ],
        );
      },
    );
  }
}

/// A setting row, built on the [MsIconRow] layout.
///
/// On the left [title] in bold and, right below, [description] in grey,
/// with tight line height; both wrap, without ellipsis. [icon] (24 px,
/// colour [tone], default the secondary text) is centred on title and
/// description; [indent] leaves its column empty.
///
/// [value] is the current value (a folder, a version, "6 GB"): it sits on
/// the right, before the [control], in grey, and wraps if space is short
/// (the text on the left keeps at least 40 % of the row).
///
/// Under 520 px of width value and control go below the text, indented
/// under it, while the icon stays centred on the text.
///
/// It has 16 px above and below; in [MsSettingList] the first and last
/// rows do not have them towards the edge (the panel gives them), see
/// [edgeTop] and [edgeBottom].
class MsSettingRow extends StatelessWidget {
  const MsSettingRow({
    super.key,
    required this.title,
    required this.control,
    this.icon,
    this.tone,
    this.indent = false,
    this.value,
    this.description,
    this.source,
    this.sourceLabel,
    this.below,
    this.edgeTop = false,
    this.edgeBottom = false,
  });

  /// Fixed origin of the value (e.g. `MINESYNC_DATA`), under the
  /// description with the padlock, as in [MsKeyRow].
  final String? source;

  /// Prefix of [source] for screen readers.
  final String? sourceLabel;

  /// Under the description (and [source]), in the text column: field
  /// footers like «Predefinito: …».
  final Widget? below;

  /// First or last row: no space towards the edge, the panel already
  /// gives it (16), so above and below the control there is the same space
  /// in every row. [MsSettingList] sets them itself.
  final bool edgeTop;
  final bool edgeBottom;

  final String title;
  final Widget control;
  final Widget? icon;

  /// Icon colour; default the secondary text.
  final MsTextTone? tone;

  /// Leaves the icon column empty (row that continues the previous one).
  final bool indent;
  final Widget? value;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final edges = _RowEdges.maybeOf(context);
    final top = edgeTop || (edges?.top ?? false);
    final bottom = edgeBottom || (edges?.bottom ?? false);
    final trail = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (value != null) ...[
          Flexible(
            child: DefaultTextStyle.merge(
              style: TextStyle(color: c.text2),
              child: value!,
            ),
          ),
          SizedBox(width: g.d(16)),
        ],
        control,
      ],
    );
    return Padding(
      padding: EdgeInsets.only(top: top ? 0 : g.d(16), bottom: bottom ? 0 : g.d(16)),
      child: _IconRowLayout(
        icon: icon,
        indent: indent,
        iconColor: tone == null ? c.text2 : msToneColor(c, tone!),
        iconSize: 24,
        text: _titleBlock(
          context,
          title,
          description,
          const [],
          below: source == null && below == null
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (source != null) _SourceLine(source: source!, label: sourceLabel),
                    if (source != null && below != null) const PixelGap(0, 8),
                    ?below,
                  ],
                ),
        ),
        control: trail,
      ),
    );
  }
}

/// Setting rows ([MsSettingRow]) separated by [MsDivider].
///
/// The first row has no space above and the last none below: the margin
/// towards the edge is given by the panel that contains the list.
class MsSettingList extends StatelessWidget {
  const MsSettingList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _dividedRows(children);
}

/// Column of rows separated by [MsDivider]; the first and last know they
/// are (see [_RowEdges]) and remove the margin towards the edge.
Widget _dividedRows(List<Widget> children) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    for (var i = 0; i < children.length; i++) ...[
      if (i > 0) const MsDivider(),
      _RowEdges(top: i == 0, bottom: i == children.length - 1, child: children[i]),
    ],
  ],
);

/// Tells a list row whether it is the first ([top]) or the last ([bottom]).
class _RowEdges extends InheritedWidget {
  const _RowEdges({required this.top, required this.bottom, required super.child});

  final bool top;
  final bool bottom;

  static _RowEdges? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_RowEdges>();

  @override
  bool updateShouldNotify(_RowEdges old) => old.top != top || old.bottom != bottom;
}

/// Height of the first line of a [MsKeyRow]'s value: the label drops by
/// (height − 24) / 2 so its first line is centred on the control.
enum MsLine {
  /// Plain text (24 px).
  text(24),

  /// Switch or button (40 px).
  toggle(40),

  /// Text field or selector (48 px).
  input(48);

  const MsLine(this.height);

  /// Height in design px.
  final double height;
}

/// Label/value row: the label in a fixed-width column, the value next to
/// it, wrapping as needed.
///
/// - The label column is 30 % of the row wide, between 180 and 280 design
///   px ([labelWidth] fixes it): rows of the same list have the same width
///   and therefore the same column. Between label and value 24.
/// - The label ([label], bold) can have below it a [hint] (small,
///   secondary, at 2 px) and a [source] row with the padlock and the name
///   in monospace (e.g. the environment variable that sets it); for screen
///   readers the row reads «[sourceLabel]: [source]».
/// - [line] says how tall the value's first line is: the label drops to
///   centre on it.
/// - With [compact] (default, read-only values) the value sits in
///   [MsCompact]: pills and small buttons are 24 high. Editors pass false.
/// - [trailing] sits all the way to the right, 16 px from the value.
///
/// It has 12 px above and below; in [MsKeyList] the first and last rows do
/// not have them towards the edge. Under 560 px of width label, value
/// (4 px lower) and [trailing] stack. No text is truncated.
class MsKeyRow extends StatelessWidget {
  const MsKeyRow({
    super.key,
    required this.label,
    required this.child,
    this.hint,
    this.source,
    this.sourceLabel,
    this.line = MsLine.text,
    this.trailing,
    this.compact = true,
    this.labelWidth,
    this.edgeTop = false,
    this.edgeBottom = false,
  });

  final String label;

  /// The value (text, pills, an editor).
  final Widget child;

  final String? hint;

  /// Fixed origin of the value (e.g. `MINESYNC_DATA`), shown with a
  /// padlock.
  final String? source;

  /// Prefix of [source] for screen readers (e.g. «impostato
  /// all'avvio»).
  final String? sourceLabel;

  final MsLine line;
  final Widget? trailing;
  final bool compact;

  /// Width of the label column in design px, instead of the one computed
  /// from the row width.
  final double? labelWidth;

  /// First or last row outside [MsKeyList]: no space towards the edge.
  final bool edgeTop;
  final bool edgeBottom;

  /// Width (design px) under which the row stacks.
  static const double narrowWidth = 560;

  /// Label column, in design px, for a row [rowWidth] design px wide: 30 %,
  /// between 180 and 280.
  static double labelWidthFor(double rowWidth) => (rowWidth * .3).clamp(180.0, 280.0);

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final edges = _RowEdges.maybeOf(context);
    final top = edgeTop || (edges?.top ?? false);
    final bottom = edgeBottom || (edges?.bottom ?? false);
    final labelBlock = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MsText(label, weight: 700),
        if (hint != null) ...[
          const PixelGap(0, 2),
          MsText.small(hint!, tone: MsTextTone.secondary),
        ],
        if (source != null) ...[
          const PixelGap(0, 2),
          _SourceLine(source: source!, label: sourceLabel),
        ],
      ],
    );
    final value = compact ? MsCompact(child: child) : child;
    return Padding(
      padding: EdgeInsets.only(top: top ? 0 : g.d(12), bottom: bottom ? 0 : g.d(12)),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth / g.d(1);
          if (w < narrowWidth) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                labelBlock,
                const PixelGap(0, 4),
                value,
                if (trailing != null) ...[const PixelGap(0, 8), trailing!],
              ],
            );
          }
          final lw = labelWidth ?? labelWidthFor(w);
          // the label drops to centre its first line on the control
          final push = (line.height - 24) / 2;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: g.d(lw),
                child: Padding(
                  padding: EdgeInsets.only(top: g.d(push)),
                  child: labelBlock,
                ),
              ),
              SizedBox(width: g.d(24)),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  heightFactor: 1,
                  child: value,
                ),
              ),
              if (trailing != null) ...[SizedBox(width: g.d(16)), trailing!],
            ],
          );
        },
      ),
    );
  }
}

/// Fixed-origin row: 16 padlock and name in tertiary monospace.
class _SourceLine extends StatelessWidget {
  const _SourceLine({required this.source, required this.label});

  final String source;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    return Semantics(
      container: true,
      label: label == null ? source : '$label: $source',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MsIcon(MsIcons.lock, size: 16, color: c.text3),
          const PixelGap(6, 0),
          Flexible(child: MsText.mono(source, tone: MsTextTone.tertiary)),
        ],
      ),
    );
  }
}

/// [MsKeyRow] rows separated by [MsDivider]; the first and last have no
/// space towards the edge (the panel gives it).
class MsKeyList extends StatelessWidget {
  const MsKeyList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _dividedRows(children);
}
