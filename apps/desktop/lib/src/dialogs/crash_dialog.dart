// The server closed unexpectedly.
import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';
import 'dialog_text.dart';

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
    return MsDialog(
      title: t.crashTitle,
      icon: const MsIcon(MsIcons.skull),
      tone: r ? MsDialogTone.normal : MsDialogTone.danger,
      onDismiss: () => onAction(CrashAction.close),
      body: MsStack(
        gap: 12,
        children: [
          dialogText(t.crashText(server, context.s.fmt.clock(crash.at), crash.savedN, r)),
          if (r)
            MsStack(
              gap: 4,
              children: [
                MsProgressMeta(
                  start: MsText.rich([
                    MsSpan(t.crashRestarting, strong: true),
                    MsSpan(' (${t.attempt(crash.attempt, crash.maxAttempts)})'),
                  ], kind: MsTextKind.small),
                ),
                MsProgress.indeterminate(
                  tone: MsProgressTone.warn,
                  semanticLabel: t.crashRestarting,
                ),
              ],
            ),
          if (crash.lastErrors.isNotEmpty)
            SizedBox(
              height: PixelScope.of(context).d(40 + 20.0 * crash.lastErrors.length),
              child: MsConsole(
                announce: false,
                wrap: false,
                liveLabel: (_) => '',
                lines: [
                  for (final l in crash.lastErrors)
                    MsConsoleLine(
                      l,
                      time: context.s.fmt.clockSeconds(crash.at),
                      level: 'ERR',
                      kind: MsLineKind.err,
                    ),
                ],
              ),
            ),
          if (!r) dialogText(t.crashConfig(server), tone: MsTextTone.secondary, small: true),
          if (crash.outOfMemory) dialogText(t.crashOom, tone: MsTextTone.secondary, small: true),
          if (r) dialogText(t.crashFriends, tone: MsTextTone.secondary, small: true),
        ],
      ),
      actions: [
        MsButton(
          label: t.console,
          variant: MsButtonVariant.ghost,
          icon: const MsIcon(MsIcons.terminal),
          onPressed: () => onAction(CrashAction.console),
        ),
        if (r)
          MsButton(label: t.dontRestart, onPressed: () => onAction(CrashAction.dontRestart))
        else
          MsButton(
            label: context.s.actions.close,
            autofocus: true,
            onPressed: () => onAction(CrashAction.close),
          ),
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
