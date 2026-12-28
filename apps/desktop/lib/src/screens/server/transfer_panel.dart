// What the server is transferring now, and how the last operation ended.
import 'package:flutter/widgets.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/space_state.dart';
import '../common.dart';
import '../errors.dart';

class TransferPanel extends StatelessWidget {
  const TransferPanel({required this.space, required this.state});
  final SpaceSummary space;
  final SpaceState state;

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    final s = strings.server;
    final f = strings.fmt;
    final t = state.transfer!;
    final op = SyncOpName.values[t.op.index];
    final frac = t.fraction;
    final eta = t.eta;
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(
          s.transfer,
          trailing: MsWrap(
            end: true,
            children: [
              if (t.background)
                MsText(
                  strings.shell.background,
                  role: MsTextRole.bodyS,
                  tone: MsTextTone.secondary,
                ),
              MsButton(
                label: strings.actions.cancel,
                variant: MsButtonVariant.text,
                size: MsButtonSize.small,
                onPressed: state.cancel,
              ),
            ],
          ),
        ),
        MsStack(
          gap: 12,
          children: [
            RichLine([
              (s.transferTitle(t.phase, op, t.target), true),
              if (t.totalFiles > 0) (' (${s.filesOf(t.files, t.totalFiles)})', false),
            ]),
            if (frac == null)
              MsLoading(label: s.transferLabel(space.name), child: const MsSkeleton(height: 12))
            else
              MsProgress(
                value: frac,
                semanticLabel: s.transferLabel(space.name),
                label: t.total > 0
                    ? s.bytesOf(
                        f.size(t.done),
                        f.size(t.total),
                        t.bytesPerSecond == null ? null : f.speed(t.bytesPerSecond!),
                      )
                    : null,
                detail: eta == null ? null : s.eta(f.timeLeft(eta)),
              ),
          ],
        ),
      ],
    );
  }
}

/// Outcome of the last operation, until it is dismissed.
class OutcomeAlert extends StatelessWidget {
  const OutcomeAlert({required this.state});
  final SpaceState state;

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    final s = strings.server;
    final close = MsButton(
      label: strings.actions.close,
      variant: MsButtonVariant.text,
      onPressed: state.clearOutcome,
    );
    final o = state.outcome!;
    return switch (o) {
      PullDone(:final result) => MsAlert(
        tone: MsTone.free,
        title: s.pulledTitle(result.n),
        text: [
          s.pulledText(result.written, result.deleted),
          if (result.backup != null) s.backupText(result.backup!),
        ].join(' '),
        actions: [close],
      ),
      PushDone(:final result) => MsAlert(
        tone: MsTone.free,
        title: result.generation == null ? s.nothingToPush : s.pushedTitle(result.generation!.n),
        text: result.kept.isEmpty ? null : s.keptText(result.kept.length, result.kept.first),
        actions: [close],
      ),
      VerifyDone(:final files, :final diff) =>
        diff.isEmpty
            ? MsAlert(
                tone: MsTone.free,
                title: s.verifyOkTitle,
                text: s.verifyOkText(files),
                actions: [close],
              )
            : MsAlert(
                tone: MsTone.stale,
                title: s.verifyDiffTitle,
                text: s.verifyDiffText(diff.changed.length, diff.removed.length, diff.added.length),
                actions: [close],
              ),
      OpFailed(:final error)
          when error is SyncException && error.kind == SyncErrorKind.dirtyLocal =>
        MsAlert(
          tone: MsTone.stale,
          title: s.dirtyTitle,
          text: s.dirtyText(
            diverged: error.diverged,
            changed: error.changed.length,
            removed: error.removed.length,
          ),
          actions: [
            close,
            if (error.diverged)
              MsButton(label: s.downloadAnyway, onPressed: () => state.pull(discardLocal: true))
            else
              MsButton(
                label: s.uploadMine,
                variant: MsButtonVariant.primary,
                size: MsButtonSize.medium,
                onPressed: state.push,
              ),
          ],
        ),
      OpFailed(:final op, :final error) => MsAlert(
        tone: MsTone.error,
        title: s.failedTitle(SyncOpName.values[op.index]),
        text: errorText(strings, error),
        actions: [close],
      ),
    };
  }
}
