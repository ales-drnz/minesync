// The top of the session: state, what is happening to the world, the transfer
// that is being waited for, the phases and the buttons that save and stop.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../dialogs/start_error_dialog.dart';
import '../../l10n/l10n.dart';
import '../../platform/diagnostics.dart';
import '../../state/app_state.dart';

/// The control of the server was lost, or the server is gone from the hub.
bool controlLost(SessionController s) =>
    s.alerts.contains('lockLost') || s.alerts.contains('spaceGone');

/// The last save is only on this PC, and nothing is uploading it any more.
bool leftBehind(SessionController s) => !s.active && s.finalUploadFailed && !controlLost(s);

/// How the session looks: [mark] is the word of the state.
typedef _Look = ({MsIconData icon, MsTone tone, String mark, String title, String text, int? step});

class StatusPanel extends StatelessWidget {
  const StatusPanel({
    super.key,
    required this.session,
    required this.onSave,
    required this.onStop,
    required this.onRetry,
    required this.onBack,
  });

  final SessionController session;
  final VoidCallback onSave;
  final VoidCallback onStop;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  _Look _look(AppStrings strings) {
    final s = session;
    final t = strings.session;
    _Look look(MsIconData icon, MsTone tone, String mark, String title, String text, [int? step]) =>
        (icon: icon, tone: tone, mark: mark, title: title, text: text, step: step);
    _Look stopped(MsTone tone, String text) =>
        look(MsIcons.stop, tone, t.markStopped, t.headStopped(s.name), text);

    if (controlLost(s)) return stopped(MsTone.neutral, t.subStopped);
    return switch (s.phase) {
      SessionPhase.syncing => look(
        MsIcons.download,
        MsTone.play,
        t.markSyncing,
        t.headSyncing(s.name),
        t.subSyncing,
        0,
      ),
      SessionPhase.conflict => look(
        MsIcons.warn,
        MsTone.stale,
        t.markSyncing,
        t.headConflict,
        t.subConflict,
        0,
      ),
      SessionPhase.starting => look(
        MsIcons.wait,
        MsTone.play,
        t.markStarting,
        t.headStarting(s.name),
        t.subStarting,
        1,
      ),
      // saves come and go while the game goes on: the phase stays the same
      SessionPhase.running when s.upload != null => look(
        MsIcons.upload,
        MsTone.play,
        strings.lock.uploading,
        t.headUploading,
        t.subUploading,
        2,
      ),
      SessionPhase.running => look(
        MsIcons.play,
        MsTone.play,
        strings.lock.playing,
        t.headRunning(s.name),
        t.subRunning,
        2,
      ),
      SessionPhase.saving => look(
        MsIcons.save,
        MsTone.play,
        t.markSaving,
        t.headSaving,
        t.subSaving,
        2,
      ),
      SessionPhase.stopping => look(
        MsIcons.wait,
        MsTone.play,
        t.markStopping,
        t.headStopping(s.name),
        t.subStopping,
        3,
      ),
      SessionPhase.finalPush => look(
        MsIcons.upload,
        MsTone.play,
        strings.lock.uploading,
        t.headUploading,
        t.subFinalPush,
        4,
      ),
      SessionPhase.ended when leftBehind(s) => stopped(MsTone.error, t.subStopped),
      SessionPhase.ended => look(
        MsIcons.check,
        MsTone.free,
        t.markEnded,
        t.headEnded(s.name),
        t.subEnded,
        5,
      ),
      SessionPhase.cancelled => look(
        MsIcons.stop,
        MsTone.neutral,
        t.markFailed,
        t.headCancelled,
        t.subCancelled,
      ),
      SessionPhase.failed => switch (s.error) {
        // it played, then it closed too many times
        null => stopped(
          MsTone.error,
          '${t.crashedOut} ${leftBehind(s) ? t.subStopped : t.subEnded}',
        ),
        final e when s.runningSince != null => stopped(
          MsTone.error,
          '${startErrorText(strings, s.name, e)} ${t.subStopped}',
        ),
        final e => look(
          MsIcons.warn,
          MsTone.error,
          t.markFailed,
          t.headFailed(s.name),
          startErrorText(strings, s.name, e),
        ),
      },
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = context.s.session;
    final s = session;
    final look = _look(context.s);
    final c = MsTheme.colorsOf(context);
    final phase = s.phase;
    final transfer = switch (phase) {
      SessionPhase.syncing => s.download,
      SessionPhase.finalPush => s.upload,
      _ => null,
    };
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: t.statusLabel,
      child: MsHero(
        colors: s.active
            ? MsSlabColors.of(c, MsTone.play)
            // no button in the red of an error
            : MsSlabColors.quiet(c, look.tone == MsTone.error ? MsTone.neutral : look.tone),
        minHeight: 0,
        top: MsStack(
          gap: 24,
          children: [
            MsSplitRow(
              minStart: 400,
              gap: 24,
              runGap: 24,
              start: MsStack(
                gap: 0,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MsWrap(
                    gap: 12,
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: MsStateMark(icon: look.icon, label: look.mark, tone: look.tone),
                      ),
                      _Time(session: s),
                    ],
                  ),
                  const PixelGap(0, 12),
                  Semantics(
                    header: true,
                    child: MsText(look.title, role: MsTextRole.headline, fitWords: true),
                  ),
                  const PixelGap(0, 4),
                  MsText(look.text),
                ],
              ),
              end: MsButtonScope(
                size: MsButtonSize.large,
                child: MsWrap(children: _buttons(context)),
              ),
            ),
            if (transfer != null)
              TransferBar(
                transfer,
                label: phase == SessionPhase.syncing ? t.downloading : t.uploading,
              ),
            if (look.step != null)
              MsSteps(
                semanticLabel: t.stepsLabel,
                current: look.step!,
                steps: [
                  for (final l in [t.stepSync, t.stepStart, t.stepPlay, t.stepStop, t.stepUpload])
                    MsStep(l),
                ],
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buttons(BuildContext context) {
    final t = context.s.session;
    final s = session;
    final phase = s.phase;
    // nothing can be asked before the server starts
    if (phase == SessionPhase.syncing) return const [];
    if (s.active) {
      final stopping = phase == SessionPhase.stopping || phase == SessionPhase.finalPush;
      return [
        MsTooltip(
          message: t.saveNowTip,
          child: MsButton(
            label: t.saveNow,
            icon: MsIcons.save,
            onPressed: phase == SessionPhase.running && s.upload == null ? onSave : null,
          ),
        ),
        MsTooltip(
          message: t.stopAndSaveTip,
          child: MsButton(
            label: stopping ? t.stopping : t.stopAndSave,
            variant: MsButtonVariant.primary,
            icon: MsIcons.stop,
            loading: stopping,
            onPressed: stopping ? null : onStop,
          ),
        ),
      ];
    }
    MsButton back([MsButtonVariant variant = MsButtonVariant.tonal]) =>
        MsButton(label: t.backToServer, variant: variant, onPressed: onBack);
    if (controlLost(s) || leftBehind(s)) {
      return [
        back(MsButtonVariant.text),
        MsButton(
          label: context.s.server.openFolder,
          icon: MsIcons.folder,
          onPressed: () => unawaited(openFolder(s.folder)),
        ),
      ];
    }
    if (phase == SessionPhase.failed && s.error != null) {
      return [
        back(),
        MsButton(
          label: context.s.actions.retry,
          variant: MsButtonVariant.primary,
          icon: MsIcons.refresh,
          onPressed: onRetry,
        ),
      ];
    }
    return [back(MsButtonVariant.primary)];
  }
}

/// How long it has been going on, or when it ended.
class _Time extends StatelessWidget {
  const _Time({required this.session});

  final SessionController session;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final t = context.s.session;
    final f = context.s.fmt;
    final since = s.runningSince ?? s.startedAt;
    final end = s.endedAt ?? s.alertAt;
    if (since == null) return const SizedBox.shrink();
    if (s.active) {
      return Ticking(
        every: const Duration(seconds: 1),
        builder: (_) =>
            MsText(t.sinceStarted(f.duration(s.now().difference(since)), f.clock(since))),
      );
    }
    if (end == null || s.runningSince == null) return const SizedBox.shrink();
    return MsText(t.endedAt(f.clock(end), f.duration(end.difference(since))));
  }
}

/// A transfer with the hub: how much, how fast, how long.
class TransferBar extends StatelessWidget {
  const TransferBar(this.info, {super.key, required this.label});

  final UploadInfo info;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.s.session;
    final f = context.s.fmt;
    final left = info.secondsLeft;
    return MsProgress(
      value: info.fraction,
      label: label,
      valueLabel: '${(info.fraction * 100).round()}%',
      detail: [
        t.transferred(f.size(info.done), f.size(info.total)),
        if (info.bytesPerSecond > 0) f.speed(info.bytesPerSecond.toDouble()),
        if (left != null) t.timeLeft(f.timeLeft(Duration(seconds: left))),
        if (info.totalFiles > 0) t.files(info.files, info.totalFiles),
      ].join(', '),
    );
  }
}
