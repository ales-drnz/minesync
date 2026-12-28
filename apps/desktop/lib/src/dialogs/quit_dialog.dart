// Quitting while a server is running: stop, save, then close.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../screens/session/session_status.dart';
import '../state/app_state.dart';

/// App close during a session: the clean shutdown starts by itself (up to
/// 60 s) and the dialog closes at the end.
class QuitDialog extends StatefulWidget {
  const QuitDialog({
    super.key,
    required this.session,
    required this.onDone,
    required this.onBackground,
    this.max = const Duration(seconds: 60),
    this.autoStop = true,
  });

  final SessionController session;

  /// Session finished (or time ran out): the app can close.
  final VoidCallback onDone;

  /// «Continue in the background»: the window hides, the shutdown goes on.
  final VoidCallback onBackground;
  final Duration max;

  /// Starts the shutdown on opening (false in previews).
  final bool autoStop;

  @override
  State<QuitDialog> createState() => _QuitDialogState();
}

class _QuitDialogState extends State<QuitDialog> {
  @override
  void initState() {
    super.initState();
    if (widget.autoStop) {
      // in a microtask, outside build (the shutdown notifies the state right
      // away) but without waiting for a frame: with the window hidden none
      // would arrive
      Future.microtask(() {
        unawaited(
          widget.session.stopAndWait(max: widget.max).then((finished) {
            if (!mounted) return;
            if (finished) return worldLeftHere(widget.session) ? null : widget.onDone();
            // time ran out with the final upload still running: closing now
            // would leave the lock taken and the world not saved on the hub, so
            // we continue in the background and the app exits when the session
            // ends
            widget.onBackground();
          }),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.s.sessionDialogs;
    return ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        final s = widget.session;
        if (!s.active && worldLeftHere(s)) return _left(context);
        // phases: notice (at once), saving (server stopping), upload, release
        final step = switch (s.phase) {
          SessionPhase.finalPush => 2,
          SessionPhase.ended || SessionPhase.failed || SessionPhase.cancelled => 4,
          _ => 1,
        };
        final up = s.upload;
        Widget row(int i, String label) {
          if (i == step && i == 2 && up != null) {
            return MsRowBox(
              child: Row(
                spacing: PixelScope.of(context).d(16),
                children: [
                  const MsIcon(MsIcons.upload),
                  Expanded(child: TransferBar(up, label: label)),
                ],
              ),
            );
          }
          return Semantics(
            liveRegion: i == step,
            child: MsListRow(
              leading: i < step
                  ? MsIcon(MsIcons.check, color: MsTheme.colorsOf(context).free)
                  : MsIcon(i == step ? MsIcons.wait : MsIcons.clock),
              title: label,
              enabled: i <= step,
              trailing: i > step
                  ? null
                  : MsText(i < step ? t.quitDone : t.quitNow, tone: MsTextTone.secondary),
            ),
          );
        }

        return MsDialog(
          title: t.quitTitle,
          icon: MsIcons.upload,
          onDismiss: () {},
          body: MsStack(
            children: [
              MsText(t.quitText(s.name)),
              MsList(
                children: [
                  row(0, t.quitStepPlayers),
                  row(1, t.quitStepSave),
                  row(2, t.quitStepUpload),
                  row(3, t.quitStepRelease),
                ],
              ),
              MsText(t.quitHint, tone: MsTextTone.secondary, role: MsTextRole.bodyS),
            ],
          ),
          actions: [MsButton(label: t.quitBackground, onPressed: widget.onBackground)],
        );
      },
    );
  }

  /// The world did not reach the hub: MineSync closes only after this is read.
  Widget _left(BuildContext context) {
    final s = widget.session;
    final t = context.s.session;
    final d = context.s.sessionDialogs;
    final (title, text, todo) = s.alerts.contains('spaceGone')
        ? (t.spaceGoneTitle(s.name), t.spaceGoneText(s.name), null)
        : s.alerts.contains('lockLost')
        ? (t.lockLostTitle(s.name), t.lockLostText(s.name), t.lockLostTodo)
        : (
            d.notUploadedTitle,
            d.endedNotUploaded(s.name),
            d.notUploadedTodo(hubFull: s.alerts.contains('hubDiskFull')),
          );
    return MsDialog(
      key: const ValueKey('left'),
      title: title,
      icon: MsIcons.warn,
      tone: MsDialogTone.danger,
      onDismiss: () {},
      body: MsStack(
        children: [
          MsText(text),
          MsFacts([
            MsFact(context.s.session.folderTerm, s.folder, mono: true),
            if (todo != null) MsFact(t.whatToDo, todo),
          ]),
        ],
      ),
      actions: [MsButton(label: d.quitClose, onPressed: widget.onDone)],
    );
  }
}

/// The last changes of [s] are only on this PC: the final upload failed, or the
/// server was taken or deleted.
bool worldLeftHere(SessionController s) => controlLost(s) || s.finalUploadFailed;

/// To be wired to `PlatformServices.window.onCloseRequested`: without an
/// active session it returns true at once; with a session it shows the
/// shutdown in progress (first it shows the window, if it was in the system
/// tray) and returns true when the world is on the hub.
/// «Continue in the background», or the time [max] running out with the shutdown still going,
/// hides the window and returns false; the app closes by itself when the
/// session ends if [onFinishedInBackground] does so. A world that did not reach
/// the hub is said before the app closes.
Future<bool> confirmQuit(
  BuildContext context, {
  Duration max = const Duration(seconds: 60),
  VoidCallback? onFinishedInBackground,
}) async {
  final app = AppStateScope.read(context);
  final s = app.session;
  if (s == null || !s.active) return true;
  // «Quit» from the system tray with the window hidden: without showing it
  // the dialog is not seen and, with the window hidden, Flutter draws no
  // frames, so the shutdown would never start
  unawaited(app.deps.platform.window.show());
  final r = await showMsDialog<bool>(
    context: context,
    builder: (ctx) => QuitDialog(
      session: s,
      max: max,
      onDone: () => Navigator.of(ctx).pop(true),
      onBackground: () {
        Navigator.of(ctx).pop(false);
        unawaited(app.deps.platform.window.hide());
        if (onFinishedInBackground == null) return;
        unawaited(
          s.done.then((_) async {
            // nobody was looking: the window comes back to say it
            if (worldLeftHere(s) && context.mounted) {
              unawaited(app.deps.platform.window.show());
              await showMsDialog<void>(
                context: context,
                builder: (ctx) => QuitDialog(
                  session: s,
                  autoStop: false,
                  onDone: () => Navigator.of(ctx).pop(),
                  onBackground: () {},
                ),
              );
            }
            onFinishedInBackground();
          }),
        );
      },
    ),
  );
  return r ?? false;
}
