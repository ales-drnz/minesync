// The server did not start.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../screens/errors.dart';
import '../state/app_state.dart';
import 'dialog_text.dart';

/// What to do after a startup error.
enum StartErrorAction { retry, settings, close }

class StartErrorDialog extends StatelessWidget {
  const StartErrorDialog({
    super.key,
    required this.server,
    required this.error,
    required this.onAction,
  });

  final String server;
  final Object error;
  final ValueChanged<StartErrorAction> onAction;

  @override
  Widget build(BuildContext context) {
    final t = context.s.sessionDialogs;
    final e = error;
    final java = e is JavaMissing ? e.required : null;
    final text = switch (e) {
      JavaMissing(:final required) => t.javaText(server, required),
      NoLaunchFound() => t.noLaunchText,
      EulaDeclined() => t.eulaDeclinedText,
      GuardMissing() => t.guardMissingText,
      ServerStillRunning() => t.serverStillRunningText,
      _ => errorText(context.s, e),
    };
    final disk = e is SyncException && e.kind == SyncErrorKind.localDiskFull;
    return MsDialog(
      title: java != null ? t.javaTitle(java) : t.startErrorTitle(server),
      tone: MsDialogTone.normal,
      icon: MsIcon(java != null ? MsIcons.java : (disk ? MsIcons.disk : MsIcons.warn)),
      onDismiss: () => onAction(StartErrorAction.close),
      body: MsStack(
        gap: 12,
        children: [
          dialogText(text),
          MsAlert(
            tone: MsAlertTone.ok,
            icon: const MsIcon(MsIcons.check),
            title: t.nothingTouched,
            text: t.nothingTouchedText,
          ),
          if (java != null) dialogText(t.javaHint(java), tone: MsTextTone.secondary, small: true),
        ],
      ),
      actions: [
        if (java != null)
          MsButton(
            label: t.openSettings,
            variant: MsButtonVariant.ghost,
            icon: const MsIcon(MsIcons.gear),
            onPressed: () => onAction(StartErrorAction.settings),
          ),
        MsButton(label: context.s.actions.close, onPressed: () => onAction(StartErrorAction.close)),
        MsButton(
          label: context.s.actions.retry,
          variant: MsButtonVariant.primary,
          icon: const MsIcon(MsIcons.refresh),
          autofocus: true,
          onPressed: () => onAction(StartErrorAction.retry),
        ),
      ],
    );
  }
}

Future<StartErrorAction> showStartError(
  BuildContext context, {
  required String server,
  required Object error,
}) async {
  final r = await showMsDialog<StartErrorAction>(
    context: context,
    builder: (ctx) =>
        StartErrorDialog(server: server, error: error, onAction: (a) => Navigator.of(ctx).pop(a)),
  );
  return r ?? StartErrorAction.close;
}
