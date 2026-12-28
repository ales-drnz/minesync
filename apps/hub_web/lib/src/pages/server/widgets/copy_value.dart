// A value with its «Copy» button.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shell/feedback.dart';

/// A value to copy: mono text and «Copy» button.
class CopyValue extends StatelessWidget {
  const CopyValue({super.key, required this.value, required this.copyLabel, this.strong = false});

  final String value;

  /// Label for screen readers («Copy fixed address»).
  final String copyLabel;
  final bool strong;

  // as in the app («How to join»): the value in its dark box and «Copy»
  // outside, on the right, square and equally tall (44)
  @override
  Widget build(BuildContext context) => MsRow(
    gap: 8,
    children: [
      MsSlot(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: MsText.mono(value, weight: strong ? 700 : null),
      ),
      MsTooltip(
        message: context.s.actions.copy,
        child: MsButton.icon(
          icon: const MsIcon(MsIcons.copy),
          semanticLabel: copyLabel,
          onPressed: () => copyText(context, value),
        ),
      ),
    ],
  );
}
