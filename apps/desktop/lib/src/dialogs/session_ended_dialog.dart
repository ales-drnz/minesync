// Outcome of a finished session.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';

class SessionEndedDialog extends StatelessWidget {
  const SessionEndedDialog({
    super.key,
    required this.session,
    required this.onPlayAgain,
    required this.onClose,
  });

  final SessionController session;
  final VoidCallback onPlayAgain;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = context.s.sessionDialogs;
    final s = session;
    final start = s.startedAt;
    final end = s.endedAt ?? s.now();
    final saved = s.lastSaved;
    final left = s.finalUploadFailed;
    return MsDialog(
      title: left ? t.notUploadedTitle : t.endedTitle,
      icon: left ? MsIcons.upload : MsIcons.check,
      tone: left ? MsDialogTone.danger : MsDialogTone.normal,
      onDismiss: onClose,
      body: MsStack(
        children: [
          MsText(left ? t.endedNotUploaded(s.name) : t.endedText(s.name)),
          MsFacts([
            if (start != null)
              MsFact(t.endedDuration, context.s.fmt.duration(end.difference(start))),
            if (s.seenPlayers.isNotEmpty) MsFact(t.endedPlayers, s.seenPlayers.join(', ')),
            MsFact(t.endedLastSave, saved == null ? t.endedNoSave : context.s.fmt.clock(saved.at)),
            if (left)
              MsFact(
                context.s.session.whatToDo,
                t.notUploadedTodo(hubFull: s.alerts.contains('hubDiskFull')),
              ),
          ]),
        ],
      ),
      actions: [
        MsButton(label: context.s.actions.close, onPressed: onClose),
        MsButton(
          label: t.playAgain,
          variant: MsButtonVariant.primary,
          icon: MsIcons.play,
          onPressed: onPlayAgain,
        ),
      ],
    );
  }
}

/// Session outcome; true if the user wants to play again.
Future<bool> showSessionEnded(BuildContext context, SessionController session) async {
  final r = await showMsDialog<bool>(
    context: context,
    builder: (ctx) => SessionEndedDialog(
      session: session,
      onPlayAgain: () => Navigator.of(ctx).pop(true),
      onClose: () => Navigator.of(ctx).pop(false),
    ),
  );
  return r ?? false;
}
