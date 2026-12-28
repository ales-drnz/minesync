// Titles of pages and sections.
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../layout/split_row.dart';
import '../layout/stack.dart';
import '../shape/pixel_grid.dart';
import '../theme.dart';
import 'button.dart';
import 'text.dart';

/// The way back to [label], above the title of a page.
class MsBackButton extends StatelessWidget {
  const MsBackButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    heightFactor: 1,
    // the icon, not the padding, is in line with the title
    child: Transform.translate(
      offset: Offset(-PixelScope.of(context).d(16), 0),
      child: MsButton(
        label: label,
        icon: MsIcons.back,
        variant: MsButtonVariant.text,
        onPressed: onPressed,
      ),
    ),
  );
}

/// The title of a page with a line [below] it and [actions] at the right.
class MsPageHead extends StatelessWidget {
  const MsPageHead({super.key, required this.title, this.text, this.actions = const [], this.back});

  final String title;

  /// One line under the title: where one is.
  final String? text;
  final List<Widget> actions;

  /// Usually an [MsBackButton].
  final Widget? back;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final head = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: g.d(4),
      children: [
        Semantics(header: true, child: MsText(title, role: MsTextRole.headline, fitWords: true)),
        if (text != null) MsText(text!, tone: MsTextTone.secondary),
      ],
    );
    final row = actions.isEmpty
        ? head
        : MsSplitRow(
            start: head,
            end: MsWrap(end: true, children: actions),
            minStart: 280,
          );
    return back == null ? row : MsStack(gap: 8, children: [back!, row]);
  }
}

/// The title of a section with [trailing] at the right: a figure, a button.
class MsSectionHead extends StatelessWidget {
  const MsSectionHead(this.title, {super.key, this.trailing, this.text});

  final String title;
  final Widget? trailing;

  /// A line under the title.
  final String? text;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final head = Semantics(header: true, child: MsText(title, role: MsTextRole.titleM));
    return Padding(
      padding: EdgeInsets.only(bottom: g.d(8)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: g.d(40)),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              heightFactor: 1,
              child: trailing == null
                  ? head
                  : MsSplitRow(start: head, end: trailing!, minStart: 160, gap: 12, runGap: 4),
            ),
          ),
          if (text != null) MsText(text!, tone: MsTextTone.secondary),
        ],
      ),
    );
  }
}
