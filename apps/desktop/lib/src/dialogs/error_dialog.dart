// Unexpected error of the app, with the details to copy.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';

/// Unexpected error (or unclean close, with [unclean]): what happened, the
/// reference to quote and «Copy details» with header, error and last log
/// lines, to paste in chat to whoever runs the hub.
class ErrorReportDialog extends StatelessWidget {
  const ErrorReportDialog({
    super.key,
    required this.details,
    required this.onClose,
    required this.onOpenLogs,
    this.reference,
    this.unclean = false,
    this.version,
  });

  /// Text copied by «Copy details» (computed on opening).
  final String Function() details;
  final VoidCallback onClose;
  final VoidCallback onOpenLogs;
  final String? reference;
  final bool unclean;
  final String? version;

  @override
  Widget build(BuildContext context) {
    final t = context.s.dialogs;
    return MsDialog(
      title: unclean ? t.uncleanTitle : t.errorTitle,
      icon: MsIcons.warn,
      tone: MsDialogTone.danger,
      onDismiss: onClose,
      body: MsStack(
        children: [
          MsText(unclean ? t.uncleanText(version) : t.errorText),
          if (reference != null)
            MsText(t.errorRef(reference!), role: MsTextRole.mono, tone: MsTextTone.secondary),
        ],
      ),
      actions: [
        MsButton(label: t.openLogs, onPressed: onOpenLogs),
        MsButton(
          label: t.copyDetails,
          icon: MsIcons.copy,
          onPressed: () => unawaited(copyText(context, details(), done: t.detailsCopied)),
        ),
        MsButton(
          label: context.s.actions.close,
          variant: MsButtonVariant.primary,
          autofocus: true,
          onPressed: onClose,
        ),
      ],
    );
  }
}
