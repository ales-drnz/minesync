// The server did not start.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../screens/errors.dart';
import '../state/app_state.dart';

/// What to do after a startup error.
enum StartErrorAction { retry, server, close }

/// Why [server] did not start, and what to do.
String startErrorText(AppStrings s, String server, Object e) {
  final t = s.sessionDialogs;
  return switch (e) {
    JavaMissing(:final required) => t.javaText(server, required),
    NoLaunchFound() => t.noLaunchText,
    EulaDeclined() => t.eulaDeclinedText,
    GuardMissing() => t.guardMissingText,
    ServerStillRunning() => t.serverStillRunningText,
    _ => errorText(s, e),
  };
}

class StartErrorDialog extends StatelessWidget {
  const StartErrorDialog({
    super.key,
    required this.server,
    required this.error,
    required this.freed,
    required this.onAction,
  });

  final String server;
  final Object error;

  /// The server was taken for the start and given back.
  final bool freed;
  final ValueChanged<StartErrorAction> onAction;

  @override
  Widget build(BuildContext context) {
    final t = context.s.sessionDialogs;
    final e = error;
    final java = e is JavaMissing ? e.required : null;
    final disk = e is SyncException && e.kind == SyncErrorKind.localDiskFull;
    return MsDialog(
      title: java != null ? t.javaTitle(java) : t.startErrorTitle(server),
      tone: MsDialogTone.warn,
      icon: java != null ? MsIcons.java : (disk ? MsIcons.disk : MsIcons.warn),
      onDismiss: () => onAction(StartErrorAction.close),
      body: MsStack(
        children: [
          MsText(startErrorText(context.s, server, e)),
          MsAlert(
            tone: MsTone.neutral,
            icon: MsIcons.check,
            title: t.nothingTouched,
            text: t.nothingTouchedText(freed: freed),
          ),
          if (java != null)
            MsText(t.javaHint(java), tone: MsTextTone.secondary, role: MsTextRole.bodyS),
        ],
      ),
      leadingActions: [
        if (java != null)
          MsButton(
            label: t.goToServer,
            icon: MsIcons.server,
            onPressed: () => onAction(StartErrorAction.server),
          ),
      ],
      actions: [
        MsButton(label: context.s.actions.close, onPressed: () => onAction(StartErrorAction.close)),
        MsButton(
          label: context.s.actions.retry,
          variant: MsButtonVariant.primary,
          icon: MsIcons.refresh,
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
  required bool freed,
}) async {
  final r = await showMsDialog<StartErrorAction>(
    context: context,
    builder: (ctx) => StartErrorDialog(
      server: server,
      error: error,
      freed: freed,
      onAction: (a) => Navigator.of(ctx).pop(a),
    ),
  );
  return r ?? StartErrorAction.close;
}
