// State of the session: pill, title, phases, download of the updates and the
// buttons that save and stop.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import 'ticking.dart';

/// How the session looks: pill, title, subtitle, current phase.
enum _Look {
  syncing,
  conflict,
  starting,
  playing,
  saving,
  uploading,
  stopping,
  finalPush,
  stopped,
  ended,
  failed,
}

class StatusPanel extends StatelessWidget {
  const StatusPanel({
    required this.session,
    required this.onSave,
    required this.onStop,
    required this.onBack,
  });

  final SessionController session;
  final VoidCallback onSave;
  final VoidCallback onStop;
  final VoidCallback onBack;

  _Look _look() {
    final s = session;
    if (s.alerts.contains('lockLost') || s.alerts.contains('spaceGone')) return _Look.stopped;
    return switch (s.phase) {
      SessionPhase.syncing => _Look.syncing,
      SessionPhase.conflict => _Look.conflict,
      SessionPhase.starting => _Look.starting,
      SessionPhase.running when s.upload != null => _Look.uploading,
      SessionPhase.running => _Look.playing,
      SessionPhase.saving => _Look.saving,
      SessionPhase.stopping => _Look.stopping,
      SessionPhase.finalPush => _Look.finalPush,
      SessionPhase.ended => _Look.ended,
      SessionPhase.failed || SessionPhase.cancelled => _Look.failed,
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = context.s.session;
    final s = session;
    final look = _look();
    final pct = ((s.upload?.fraction ?? 0) * 100).round();
    final (tone, pill, head, sub) = switch (look) {
      _Look.syncing => (
        MsStatusTone.info,
        s.download == null
            ? t.pillSyncing
            : t.pillSyncingPercent((s.download!.fraction * 100).round()),
        t.headSyncing(s.name),
        t.subSyncing,
      ),
      _Look.conflict => (MsStatusTone.warn, t.pillSyncing, t.headConflict, t.subConflict),
      _Look.starting => (MsStatusTone.info, t.pillStarting, t.headStarting(s.name), t.subStarting),
      _Look.playing => (MsStatusTone.ok, t.pillRunning, t.headRunning(s.name), t.subRunning),
      _Look.saving => (MsStatusTone.info, t.pillSaving, t.headSaving, t.subSaving),
      _Look.uploading => (MsStatusTone.info, t.pillUploading(pct), t.headUploading, t.subUploading),
      _Look.stopping => (MsStatusTone.warn, t.pillStopping, t.headStopping(s.name), t.subStopping),
      _Look.finalPush => (
        MsStatusTone.warn,
        t.pillFinalPush,
        t.headStopping(s.name),
        t.subStopping,
      ),
      _Look.stopped => (MsStatusTone.err, t.pillStopped, t.headStopped, t.subStopped(s.name)),
      _Look.ended => (
        MsStatusTone.neutral,
        t.pillEnded,
        t.headEnded(s.name),
        s.finalUploadFailed ? t.subEndedNotUploaded : t.subEnded,
      ),
      _Look.failed => (MsStatusTone.err, t.pillFailed, t.headFailed(s.name), ''),
    };
    final step = switch (look) {
      _Look.syncing || _Look.conflict => 0,
      _Look.starting => 1,
      _Look.playing || _Look.stopped => 2,
      _Look.saving => 3,
      _Look.uploading => 4,
      _Look.stopping || _Look.finalPush => 5,
      _Look.ended => 6,
      _Look.failed => s.runningSince == null ? 1 : 2,
    };
    final since = s.runningSince ?? s.startedAt;
    final canSave = look == _Look.playing;
    final stopping = look == _Look.stopping || look == _Look.finalPush;
    final live = s.active;

    final buttons = MsRow(
      children: [
        if (live) ...[
          // Ctrl+S stays as a shortcut, without a visible hint
          MsTooltip(
            message: t.saveNowTip,
            child: MsButton(
              label: t.saveNow,
              icon: const MsIcon(MsIcons.save),
              onPressed: canSave ? onSave : null,
            ),
          ),
          MsTooltip(
            message: t.stopAndSaveTip,
            child: MsButton(
              label: stopping ? t.stopping : t.stopAndSave,
              variant: MsButtonVariant.danger,
              icon: const MsIcon(MsIcons.stop),
              loading: stopping,
              onPressed: stopping || look == _Look.syncing ? null : onStop,
            ),
          ),
        ] else
          MsButton(label: t.backToServer, variant: MsButtonVariant.primary, onPressed: onBack),
      ],
    );

    return MsPanel(
      raised: true,
      semanticLabel: t.statusLabel,
      child: MsStack(
        gap: 16,
        children: [
          _HeadRow(
            buttons: buttons,
            text: MsStack(
              gap: 8,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MsRow(
                  children: [
                    // while playing it shows like the lock in the rest of the
                    // app (blue, "play"); the other states stay solid pills
                    Semantics(
                      liveRegion: true,
                      child: look == _Look.playing
                          ? MsLock(label: pill, state: MsLockState.play)
                          : MsPill(pill, tone: tone, solid: true),
                    ),
                    if (since != null && live)
                      Ticking(
                        builder: (context) => MsText.small(
                          t.sinceStarted(
                            context.s.fmt.duration(s.now().difference(since)),
                            context.s.fmt.clock(since),
                          ),
                          tone: MsTextTone.secondary,
                        ),
                      ),
                  ],
                ),
                MsText(head, kind: MsTextKind.h2),
                if (sub.isNotEmpty) MsText(sub, tone: MsTextTone.secondary),
                // download of updates: like the upload, with bytes, speed, time
                // remaining and file
                if (look == _Look.syncing && s.download != null)
                  _DownloadProgress(info: s.download!),
              ],
            ),
          ),
          _Steps(current: step),
        ],
      ),
    );
  }
}

/// Text on the left and buttons on the right; below, if there is not enough
/// room.
class _HeadRow extends StatelessWidget {
  const _HeadRow({required this.text, required this.buttons});
  final Widget text;
  final Widget buttons;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < g.d(820)
          ? MsStack(
              gap: 16,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [text, buttons],
            )
          : Row(
              children: [
                Expanded(child: text),
                SizedBox(width: g.d(24)),
                buttons,
              ],
            ),
    );
  }
}

/// The six phases of the session, with the same step indicator as the
/// wizard: done with a tick, the current one filled, future ones dimmed.
class _Steps extends StatelessWidget {
  const _Steps({required this.current});

  final int current;

  @override
  Widget build(BuildContext context) {
    final t = context.s.session;
    return MsSteps(
      semanticLabel: t.stepsLabel,
      current: current,
      steps: [
        for (final l in [t.stepSync, t.stepStart, t.stepPlay, t.stepSave, t.stepHub, t.stepStop])
          MsStep(l),
      ],
    );
  }
}

/// Download bar of the updates, in the «Update» phase.
class _DownloadProgress extends StatelessWidget {
  const _DownloadProgress({required this.info});
  final UploadInfo info;

  @override
  Widget build(BuildContext context) {
    final t = context.s.session;
    final f = context.s.fmt;
    final left = info.secondsLeft;
    return MsStack(
      gap: 4,
      children: [
        MsProgress(value: info.fraction, semanticLabel: t.downloadProgress),
        MsProgressMeta(
          start: MsText.small(
            [
              t.uploadMeta(f.size(info.done), f.size(info.total), f.size(info.bytesPerSecond)),
              if (info.totalFiles > 0) t.downloadFiles(info.files, info.totalFiles),
            ].join(' · '),
            tabular: true,
          ),
          end: left == null ? null : MsText.small(t.timeLeft(f.timeLeft(Duration(seconds: left)))),
        ),
      ],
    );
  }
}
