// What needs attention, above the page.
import 'dart:ui' show SemanticsRole;

import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../layout/split_row.dart';
import '../layout/stack.dart';
import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'button.dart';
import 'chip.dart';
import 'text.dart';

/// A notice: [icon], [title], [text] and at most two [actions], of the medium
/// size; on a phone the actions are below, as wide as it.
///
/// Read as soon as it appears; an [MsTone.error] interrupts.
class MsAlert extends StatelessWidget {
  const MsAlert({
    super.key,
    required this.title,
    this.text,
    this.tone = MsTone.neutral,
    this.icon,
    this.actions = const [],
    this.body,
  });

  final String title;
  final String? text;
  final MsTone tone;

  /// Without it, the one of [tone].
  final MsIconData? icon;
  final List<Widget> actions;

  /// More than a text: a list, a progress.
  final Widget? body;

  @override
  Widget build(BuildContext context) {
    assert(actions.length <= 2, 'two buttons at most');
    final g = PixelScope.of(context);
    final colors = MsSlabColors.of(MsTheme.colorsOf(context), tone);
    final phone = MsTheme.phoneOf(context);
    final buttons = [for (final a in actions) MsButtonScope(size: MsButtonSize.medium, child: a)];
    final head = Row(
      spacing: g.d(16),
      children: [
        MsIcon(
          icon ??
              switch (tone) {
                MsTone.free => MsIcons.check,
                MsTone.stale || MsTone.error => MsIcons.warn,
                _ => MsIcons.info,
              },
          size: 32,
        ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MsText(title, role: MsTextRole.titleS),
              if (text != null) MsText(text!),
              if (body != null)
                Padding(
                  padding: EdgeInsets.only(top: g.d(8)),
                  child: body,
                ),
            ],
          ),
        ),
      ],
    );
    return Semantics(
      role: tone == MsTone.error ? SemanticsRole.alert : SemanticsRole.status,
      container: true,
      child: MsSurface(
        corners: const MsCorners.all(3),
        // a dialog has the colour of a neutral slab
        color: tone == MsTone.neutral && MsDialogArea.of(context)
            ? MsTheme.colorsOf(context).surfaceContainerHighest
            : colors.slab,
        ink: colors.ink,
        slab: colors,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: g.d(20), vertical: g.d(16)),
          child: actions.isEmpty
              ? head
              : phone
              ? MsStack(
                  children: [
                    head,
                    MsStack(gap: 8, children: buttons),
                  ],
                )
              : MsSplitRow(
                  start: head,
                  end: MsWrap(end: true, children: buttons),
                  minStart: 288,
                ),
        ),
      ),
    );
  }
}
