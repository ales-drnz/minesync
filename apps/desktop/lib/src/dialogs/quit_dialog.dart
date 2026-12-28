// Quitting while a server is running: stop, save, then close.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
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
            // time ran out with the final upload still running: closing now
            // would leave the lock taken and the world not saved on the hub, so
            // we continue in the background and the app exits when the session
            // ends
            finished ? widget.onDone() : widget.onBackground();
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
        final c = MsTheme.colorsOf(context);
        // phases: notice (at once), saving (server stopping), upload, release
        final step = switch (s.phase) {
          SessionPhase.stopping => 1,
          SessionPhase.finalPush => 2,
          SessionPhase.ended || SessionPhase.failed || SessionPhase.cancelled => 4,
          _ => 1,
        };
        final up = s.upload;
        Widget row(int i, String label) {
          final done = i < step;
          final now = i == step;
          return Row(
            spacing: PixelScope.of(context).d(12),
            children: [
              SizedBox(
                width: PixelScope.of(context).d(16),
                child: done
                    ? MsIcon(MsIcons.check, color: c.primary)
                    : now
                    ? MsIcon(MsIcons.wait, color: c.primary)
                    : MsIcon(MsIcons.stop, color: c.onSurfaceVariant),
              ),
              Expanded(
                child: MsText(label, tone: done || now ? MsTextTone.primary : MsTextTone.secondary),
              ),
              if (now && i == 2 && up != null)
                MsText('${(up.fraction * 100).round()}%', role: MsTextRole.bodyS),
            ],
          );
        }

        return MsDialog(
          title: t.quitTitle,
          icon: MsIcons.save,
          onDismiss: () {},
          body: MsStack(
            gap: 12,
            children: [
              MsText(t.quitText(s.name)),
              Semantics(
                container: true,
                liveRegion: true,
                child: MsStack(
                  gap: 4,
                  children: [
                    row(0, t.quitStepPlayers),
                    row(1, t.quitStepSave),
                    row(2, t.quitStepUpload),
                    row(3, t.quitStepRelease),
                  ],
                ),
              ),
              if (up != null)
                MsProgress(value: up.fraction, semanticLabel: t.quitProgress)
              else
                MsLoading(label: t.quitProgress, child: const MsSkeleton(height: 12)),
              MsText(t.quitHint, tone: MsTextTone.secondary, role: MsTextRole.bodyS),
            ],
          ),
          actions: [
            MsButton(
              label: t.quitBackground,
              variant: MsButtonVariant.text,
              onPressed: widget.onBackground,
            ),
          ],
        );
      },
    );
  }
}

/// To be wired to `PlatformServices.window.onCloseRequested`: without an
/// active session it returns true at once; with a session it shows the
/// shutdown in progress (first it shows the window, if it was in the system
/// tray) and returns true when the world is on the hub.
/// «Continue in the background», or the time [max] running out with the shutdown still going,
/// hides the window and returns false; the app closes by itself when the
/// session ends if [onFinishedInBackground] does so.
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
        if (onFinishedInBackground != null) unawaited(s.done.then((_) => onFinishedInBackground()));
      },
    ),
  );
  return r ?? false;
}
