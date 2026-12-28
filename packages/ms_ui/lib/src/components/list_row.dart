// Rows: mods, players, members, files, facts, choices.
import 'package:flutter/widgets.dart';

import '../layout/equal_row.dart';
import '../layout/split_row.dart';
import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'button.dart';
import 'pressable.dart';

/// Where a row is in its list: it decides the corners.
class MsRowPlace extends InheritedWidget {
  const MsRowPlace({
    super.key,
    this.corners = const MsCorners.all(3),
    this.dense = false,
    required super.child,
  });

  /// Corners of the row at rest: 3 where the list ends, 0 where it goes on.
  final MsCorners corners;
  final bool dense;

  static MsRowPlace? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MsRowPlace>();

  @override
  bool updateShouldNotify(MsRowPlace old) => old.corners != corners || old.dense != dense;
}

/// Rows 4 dp apart. The first and the last take the corners of the ends, so
/// the rows are the same wherever they are.
///
/// [MsList.builder] builds only the rows on the screen: it is a scroll view, or
/// a sliver with [sliver]. [dense] rows are at least 48 high (facts) instead of
/// 64. With [columns] the rows go side by side, on one column on a phone.
class MsList extends StatelessWidget {
  const MsList({
    super.key,
    required List<Widget> this.children,
    this.semanticLabel,
    this.dense = false,
    this.columns = 1,
  }) : itemCount = 0,
       itemBuilder = null,
       controller = null,
       padding = 0,
       shrinkWrap = false,
       sliver = false;

  const MsList.builder({
    super.key,
    required this.itemCount,
    required NullableIndexedWidgetBuilder this.itemBuilder,
    this.semanticLabel,
    this.dense = false,
    this.controller,
    this.padding = 4,
    this.shrinkWrap = false,
    this.sliver = false,
  }) : children = null,
       columns = 1;

  final List<Widget>? children;
  final int itemCount;
  final NullableIndexedWidgetBuilder? itemBuilder;
  final String? semanticLabel;
  final bool dense;
  final int columns;
  final ScrollController? controller;

  /// Space around the scrolling rows, in dp: the focus shape needs 4.
  final double padding;
  final bool shrinkWrap;

  /// Returns a sliver for a [CustomScrollView].
  final bool sliver;

  Widget _place(int i, int count, Widget child) => MsRowPlace(
    corners: MsCorners.vertical(top: i == 0 ? 3 : 0, bottom: i == count - 1 ? 3 : 0),
    dense: dense,
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final gap = g.d(4);
    final builder = itemBuilder;
    if (builder != null) {
      Widget? item(BuildContext context, int i) {
        final row = builder(context, i);
        return row == null ? null : _place(i, itemCount, row);
      }

      Widget space(BuildContext _, int _) => SizedBox(height: gap);
      if (sliver) {
        return SliverList.separated(
          itemCount: itemCount,
          itemBuilder: item,
          separatorBuilder: space,
        );
      }
      return Semantics(
        container: true,
        explicitChildNodes: true,
        label: semanticLabel,
        child: ListView.separated(
          controller: controller,
          shrinkWrap: shrinkWrap,
          padding: EdgeInsets.all(g.d(padding)),
          itemCount: itemCount,
          itemBuilder: item,
          separatorBuilder: space,
        ),
      );
    }
    final kids = children!;
    final cols = MsTheme.phoneOf(context) ? 1 : columns;
    final Widget body;
    if (cols == 1) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: gap,
        children: [for (final (i, c) in kids.indexed) _place(i, kids.length, c)],
      );
    } else {
      final rows = (kids.length / cols).ceil();
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: gap,
        children: [
          for (var r = 0; r < rows; r++)
            MsEqualRow(
              gap: 4,
              children: [
                for (var k = 0; k < cols; k++)
                  r * cols + k >= kids.length
                      ? const SizedBox.shrink()
                      : MsRowPlace(
                          corners: MsCorners(
                            r == 0 && k == 0 ? 3 : 0,
                            r == 0 && (k == cols - 1 || k == kids.length - 1) ? 3 : 0,
                            r * cols + k == kids.length - 1 ||
                                    (k == cols - 1 && (r + 1) * cols + k >= kids.length)
                                ? 3
                                : 0,
                            r == rows - 1 && k == 0 ? 3 : 0,
                          ),
                          dense: dense,
                          child: kids[r * cols + k],
                        ),
              ],
            ),
        ],
      );
    }
    return Semantics(container: true, explicitChildNodes: true, label: semanticLabel, child: body);
  }
}

/// The surface of a row, with anything in it; `MsListRow` is the usual one.
///
/// With [onPressed] the whole row is a button named [semanticLabel]; other
/// controls inside keep their own target and focus.
class MsRowBox extends StatelessWidget {
  const MsRowBox({
    super.key,
    required this.child,
    this.onPressed,
    this.pressable = false,
    this.selected,
    this.wrapSemantics,
    this.semanticLabel,
    this.controls = false,
    this.padding,
    this.minHeight,
    this.focusNode,
    this.autofocus = false,
    this.shortcuts,
    this.actions,
    this.forcedStates,
  });

  final Widget child;
  final VoidCallback? onPressed;

  /// True for a row that can be pressed in general: without [onPressed] it is
  /// then disabled, not still.
  final bool pressable;

  /// Chosen or not; null where the row is not a choice.
  final bool? selected;

  /// Instead of the semantics of a button: a radio, a checkbox.
  final Widget Function(Widget child)? wrapSemantics;
  final String? semanticLabel;

  /// There are other controls in [child].
  final bool controls;

  /// In dp; 12 above and below and 16 at the sides, or 8 and 16 in a dense list.
  final EdgeInsets? padding;
  final double? minHeight;
  final FocusNode? focusNode;
  final bool autofocus;
  final Map<ShortcutActivator, Intent>? shortcuts;
  final Map<Type, Action<Intent>>? actions;
  final MsStates? forcedStates;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final place = MsRowPlace.maybeOf(context);
    final dense = place?.dense ?? false;
    final raised = MsSurfaceScope.raisedOf(context);
    final chosen = selected ?? false;
    final pad = padding ?? EdgeInsets.symmetric(horizontal: 16, vertical: dense ? 8 : 12);

    Widget surface(MsStates s) => MsSurface(
      corners: chosen || s.hovered || s.pressed || s.focused
          ? const MsCorners.all(3)
          : place?.corners ?? const MsCorners.all(3),
      color: chosen
          ? c.secondaryContainer
          : (raised ? c.surfaceContainerHighest : c.surfaceContainer),
      ink: chosen ? c.onSecondaryContainer : c.onSurface,
      secondary: chosen ? c.onSecondaryContainer : c.onSurfaceVariant,
      raised: true,
      overlay: s.overlay,
      focused: s.focused,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: g.d(minHeight ?? (dense ? 48 : 64))),
        child: Padding(
          padding: pad * g.d(1),
          child: MsButtonScope(
            dense: true,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 1,
              heightFactor: 1,
              child: child,
            ),
          ),
        ),
      ),
    );

    if (onPressed == null && !pressable) {
      final still = surface(forcedStates ?? const MsStates());
      return semanticLabel == null
          ? still
          : Semantics(container: true, label: semanticLabel, child: still);
    }
    final press = MsPressable(
      enabled: onPressed != null,
      onPressed: onPressed,
      focusNode: focusNode,
      autofocus: autofocus,
      forced: forcedStates,
      shortcuts: shortcuts,
      actions: actions,
      childrenFocusable: controls,
      builder: (context, s) => surface(s),
    );
    final named =
        wrapSemantics?.call(press) ??
        Semantics(
          container: true,
          button: true,
          selected: selected,
          enabled: onPressed != null,
          label: semanticLabel,
          child: press,
        );
    final row = controls ? named : MergeSemantics(child: named);
    return onPressed == null ? Opacity(opacity: .38, child: row) : row;
  }
}

/// A row: [leading], [title] with [meta] below, [trailing].
class MsListRow extends StatelessWidget {
  const MsListRow({
    super.key,
    required this.title,
    this.meta = const [],
    this.leading,
    this.trailing,
    this.below,
    this.onPressed,
    this.selected,
    this.enabled = true,
    this.mono = false,
    this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
    this.forcedStates,
  });

  final String title;

  /// Second line, joined by commas: a version, who and when.
  final List<String> meta;

  /// An `MsIcon`, an `MsAvatar`, a number.
  final Widget? leading;

  /// Chips, figures and controls; it goes to a line of its own when the row is
  /// too narrow for its text.
  final Widget? trailing;

  /// Under the text, as wide as it.
  final Widget? below;
  final VoidCallback? onPressed;

  /// Chosen or not, for a row that opens something beside the list.
  final bool? selected;

  /// False dims it: a mod that is off, which can still be opened.
  final bool enabled;

  /// The title is a path or a file name.
  final bool mono;

  /// Read instead of the title and the second line.
  final String? semanticLabel;
  final FocusNode? focusNode;
  final bool autofocus;
  final MsStates? forcedStates;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return MsRowBox(
      onPressed: onPressed,
      selected: selected,
      semanticLabel: semanticLabel,
      controls: trailing != null,
      focusNode: focusNode,
      autofocus: autofocus,
      forcedStates: forcedStates,
      child: Builder(
        builder: (context) {
          final secondary = MsSurfaceScope.secondaryOf(context);
          final text = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: MsTheme.textOf(
                  context,
                  mono ? MsTextRole.mono : MsTextRole.label,
                  color: enabled ? null : secondary,
                ),
              ),
              if (meta.isNotEmpty)
                Text(
                  meta.join(', '),
                  style: MsTheme.textOf(context, MsTextRole.bodyS, color: secondary),
                ),
              if (below != null)
                Padding(
                  padding: EdgeInsets.only(top: g.d(8)),
                  child: below,
                ),
            ],
          );
          final named = ExcludeSemantics(excluding: semanticLabel != null, child: text);
          return Row(
            spacing: g.d(16),
            children: [
              ?leading,
              Expanded(
                child: trailing == null
                    ? named
                    : MsSplitRow(start: named, end: trailing!, minStart: 160),
              ),
            ],
          );
        },
      ),
    );
  }
}
