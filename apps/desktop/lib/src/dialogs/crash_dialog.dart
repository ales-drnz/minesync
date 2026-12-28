// The server closed unexpectedly.
import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';

enum CrashAction { console, dontRestart, close }

class CrashDialog extends StatelessWidget {
  const CrashDialog({super.key, required this.server, required this.crash, required this.onAction});

  final String server;
  final CrashInfo crash;
  final ValueChanged<CrashAction> onAction;

  @override
  Widget build(BuildContext context) {
    final t = context.s.sessionDialogs;
    final r = crash.restarting;
    final console = MsButton(
      label: t.console,
      icon: MsIcons.terminal,
      onPressed: () => onAction(CrashAction.console),
    );
    return MsDialog(
      title: t.crashTitle,
      icon: MsIcons.skull,
      tone: MsDialogTone.danger,
      onDismiss: () => onAction(CrashAction.close),
      body: MsStack(
        children: [
          MsText(t.crashText(server, context.s.fmt.clock(crash.at), restarting: r)),
          if (r) MsText(t.crashRestarting(crash.attempt, crash.maxAttempts), strong: true),
          if (crash.lastErrors.isNotEmpty)
            MsRowBox(child: MsText(crash.lastErrors.join('\n'), role: MsTextRole.mono)),
          if (!r) MsText(t.crashConfig(server), tone: MsTextTone.secondary),
          if (crash.outOfMemory) MsText(t.crashOom, tone: MsTextTone.secondary),
        ],
      ),
      // the first one leaves things as they go
      actions: r
          ? [
              console,
              MsButton(label: t.dontRestart, onPressed: () => onAction(CrashAction.dontRestart)),
            ]
          : [
              MsButton(
                label: context.s.actions.close,
                onPressed: () => onAction(CrashAction.close),
              ),
              console,
            ],
    );
  }
}

Future<CrashAction> showCrashDialog(
  BuildContext context, {
  required String server,
  required CrashInfo crash,
  ValueListenable<CrashInfo?>? latest,
}) async {
  // with [latest] the dialog always shows the latest crash: a new crash while
  // it is open updates it instead of opening another one on top
  Widget dialog(BuildContext ctx, CrashInfo c) =>
      CrashDialog(server: server, crash: c, onAction: (a) => Navigator.of(ctx).pop(a));
  final r = await showMsDialog<CrashAction>(
    context: context,
    builder: (ctx) => latest == null
        ? dialog(ctx, crash)
        : ValueListenableBuilder<CrashInfo?>(
            valueListenable: latest,
            builder: (ctx, c, _) => dialog(ctx, c ?? crash),
          ),
  );
  return r ?? CrashAction.close;
}
