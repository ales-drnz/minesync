// Loading or error of a section.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shell/feedback.dart';

/// Content while a part has not arrived yet or has failed.
class SectionLoad extends StatelessWidget {
  const SectionLoad({super.key, this.error, required this.title, this.onRetry});

  final Object? error;
  final String title;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (error == null) {
      return const MsStack(
        gap: 12,
        children: [MsSkeleton.title(), MsSkeleton.text(), MsSkeleton.short()],
      );
    }
    final s = context.s;
    return MsAlert(
      tone: MsAlertTone.err,
      title: title,
      text: errorText(s, error!),
      actions: [
        if (onRetry != null)
          MsButton(
            label: s.actions.retry,
            size: MsButtonSize.sm,
            icon: const MsIcon(MsIcons.refresh),
            onPressed: onRetry,
          ),
      ],
    );
  }
}
