// Loading or error of a section.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../widgets/feedback.dart';

/// Content while a part has not arrived yet or has failed.
class SectionLoad extends StatelessWidget {
  const SectionLoad({super.key, this.error, required this.title, this.onRetry});

  final Object? error;
  final String title;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    if (error == null) {
      return MsLoading(
        label: s.actions.loading,
        child: const MsStack(
          gap: 12,
          children: [MsSkeleton(part: .6, height: 28), MsSkeleton(), MsSkeleton(part: .8)],
        ),
      );
    }
    return MsAlert(
      tone: MsTone.error,
      title: title,
      text: errorText(s, error!),
      actions: [
        if (onRetry != null)
          MsButton(label: s.actions.retry, icon: MsIcons.refresh, onPressed: onRetry),
      ],
    );
  }
}
