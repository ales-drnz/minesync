// Panel of a group of settings.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import 'setting_row.dart';

/// A section like an app settings page: at the top the name (h2) with the intro
/// text below and, on the right, «no restart» and the other actions; below, the
/// box with the rows, without a title (the head provides it). The section icon
/// lives in the menu.
class SectionPanel extends StatelessWidget {
  const SectionPanel({
    super.key,
    required this.title,
    required this.children,
    this.lead,
    this.hot = true,
    this.actions = const [],
    this.foot = const [],
  });

  final String title;

  final String? lead;
  final bool hot;
  final List<Widget> actions;
  final List<Widget> children;
  final List<Widget> foot;

  @override
  Widget build(BuildContext context) {
    final s = context.s.admin;
    final g = PixelScope.of(context);
    final trail = [
      ...actions,
      // on the phone «no restart» would take room away from the title
      if (hot && !narrow(context))
        MsPill(s.hotChip, tone: MsStatusTone.ok, icon: const MsIcon(MsIcons.signal)),
    ];
    final head = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: MsStack(
              gap: 4,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MsText(title, kind: MsTextKind.h2),
                if (lead != null) MsText(lead!, tone: MsTextTone.secondary),
              ],
            ),
          ),
        ),
        if (trail.isNotEmpty) ...[SizedBox(width: g.d(16)), MsRow(gap: 8, children: trail)],
      ],
    );
    return MsStack(
      gap: 16,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        MsPanel(
          semanticLabel: title,
          foot: foot,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // the first row has no space above: the panel provides it
              for (var i = 0; i < children.length; i++)
                i == 0 ? FirstRow(child: children[i]) : children[i],
            ],
          ),
        ),
      ],
    );
  }
}
