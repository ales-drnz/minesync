// Unexpected error of the app, with the details to copy.
import 'dart:async';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../app.dart' show ToastScope;
import '../l10n/l10n.dart';
import 'dialog_text.dart';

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
      icon: const MsIcon(MsIcons.warn),
      onDismiss: onClose,
      body: MsStack(
        gap: 12,
        children: [
          dialogText(unclean ? t.uncleanText(version) : t.errorText),
          if (reference != null) MsText.mono(t.errorRef(reference!), tone: MsTextTone.secondary),
        ],
      ),
      actions: [
        MsButton(label: t.openLogs, variant: MsButtonVariant.ghost, onPressed: onOpenLogs),
        MsButton(label: context.s.actions.close, onPressed: onClose),
        MsButton(
          label: t.copyDetails,
          variant: MsButtonVariant.primary,
          icon: const MsIcon(MsIcons.copy),
          autofocus: true,
          onPressed: () {
            unawaited(Clipboard.setData(ClipboardData(text: details())));
            ToastScope.maybeOf(
              context,
            )?.show(MsToastData(title: t.detailsCopied, tone: MsToastTone.ok));
          },
        ),
      ],
    );
  }
}
