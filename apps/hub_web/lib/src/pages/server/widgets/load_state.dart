// Loading or error of the data of a server.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shell/feedback.dart';

/// Loading or error box with «Retry».
class LoadState extends StatelessWidget {
  const LoadState({super.key, required this.error, required this.onRetry, this.title});

  final Object? error;
  final VoidCallback onRetry;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    if (error == null) {
      return const MsStack(
        gap: 12,
        children: [MsSkeleton.title(), MsSkeleton.text(), MsSkeleton.short()],
      );
    }
    return MsAlert(
      tone: MsAlertTone.err,
      title: title ?? s.server.loadError,
      text: errorText(s, error!),
      actions: [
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
