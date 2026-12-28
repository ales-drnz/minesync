// The bar with the changes to apply.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import 'apply_dialogs.dart';
import 'mod_dialogs.dart';
import 'mod_labels.dart';

class PendingBar extends StatelessWidget {
  const PendingBar({super.key, required this.space, required this.mp});
  final SpaceSummary space;
  final ModpackController mp;

  Future<void> _apply(BuildContext context) async {
    final diff = mp.changes;
    if (diff == null) return;
    final head = space.headN;
    if (mp.locked) {
      final app = AppStateScope.read(context);
      final l = space.lock!;
      final queue = await showLockedApplyDialog(
        context,
        holder: l.name,
        server: space.name,
        changes: mp.changeCount,
        next: head + 1,
        since: context.s.fmt.duration(
          app.now().difference(DateTime.fromMillisecondsSinceEpoch(l.since)),
        ),
        online: l.info.players.length,
        saving: isSaving(l),
      );
      if (queue) mp.queueApply(true);
      return;
    }
    final ok = await showApplyConfirmDialog(
      context,
      diff: diff,
      server: space.name,
      next: head + 1,
      head: head,
      packIsNew: mp.firstSetup,
    );
    if (ok) await mp.apply();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final st = mp.applyState;
    final diff = mp.changes;
    final lines = diff == null
        ? const <String>[]
        : changeLines(context, diff, packIsNew: mp.firstSetup);
    final who = mp.holder;
    final saving = space.lock != null && isSaving(space.lock!);
    switch (st) {
      case Applying(:final step, :final done, :final total, :final current):
        return MsPanel(
          raised: true,
          semanticLabel: s.changesLabel,
          child: MsStack(
            gap: 8,
            children: [
              MsText(s.applyStep(step), weight: 700),
              MsProgress(value: total > 0 ? (done / total).clamp(0.0, 1.0) : null),
              if (current != null) MsText.small(s.downloading(current), tone: MsTextTone.secondary),
            ],
          ),
        );
      case ApplyDone(:final n):
        return MsAlert(
          title: n == null ? s.appliedNothing : s.applied(n),
          text: s.appliedText,
          tone: MsAlertTone.ok,
          actions: [
            MsButton(
              label: context.s.actions.close,
              size: MsButtonSize.sm,
              onPressed: mp.clearApply,
            ),
          ],
        );
      case ApplyFailed(:final reason, :final error, :final mods)
          when !mp.dirty || reason != 'locked':
        return MsAlert(
          title: s.applyFailed,
          text: [
            s.applyFailedText(reason, error),
            if (mods.isNotEmpty) mods.map(modName).join(', '),
          ].join(' '),
          tone: MsAlertTone.err,
          actions: [
            for (final m in mods)
              if (m.source == PackSource.curseforge && mp.root != null)
                MsButton(
                  label: s.cfTitle(modName(m)),
                  size: MsButtonSize.sm,
                  onPressed: () => showCurseForgeDialog(
                    context,
                    m,
                    root: mp.root!,
                    loader: mp.draft!.loader,
                    mcVersion: mp.draft!.mcVersion,
                  ),
                ),
            if (mp.dirty)
              MsButton(
                label: context.s.actions.retry,
                size: MsButtonSize.sm,
                onPressed: () => _apply(context),
              ),
            MsButton(
              label: context.s.actions.close,
              size: MsButtonSize.sm,
              onPressed: mp.clearApply,
            ),
          ],
        );
      default:
        break;
    }
    if (!mp.dirty) return const SizedBox.shrink();
    final waiting = mp.modrinthDown && (diff?.added.isNotEmpty ?? false);
    final note = mp.queued && who != null
        ? s.queuedText(who, saving: saving)
        : who != null
        ? s.lockedBar(who, space.name, saving: saving)
        : waiting
        ? s.waitingModrinthText
        : s.appliesNext;
    // count with the help in the "i" tooltip, below the first changes
    final gap = PixelScope.of(context).d(8);
    final summary = MsStack(
      gap: 4,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(child: MsText('${mp.changeCount} ${s.changes(mp.changeCount)}', weight: 700)),
            SizedBox(width: gap),
            MsTooltip(
              message: note,
              child: Semantics(label: note, child: const MsIcon(MsIcons.info)),
            ),
          ],
        ),
        // the changes that fit whole, then "and N more": no labels
        // cut in half at the edge
        MsMeta([if (waiting) s.waitingModrinth, ...lines], maxLines: 1, more: s.andMore),
      ],
    );
    // as in dialogs and in the wizard: «Cancel» then the main action, on
    // the right even when they wrap
    final actions = MsRow(
      gap: 8,
      end: true,
      children: [
        MsButton(label: s.discard, size: MsButtonSize.sm, onPressed: mp.discard),
        if (who != null)
          mp.queued
              ? MsButton(
                  label: s.unqueue,
                  size: MsButtonSize.sm,
                  onPressed: () => mp.queueApply(false),
                )
              : MsButton(
                  label: s.applyWhen(who, saving: saving),
                  size: MsButtonSize.sm,
                  variant: MsButtonVariant.primary,
                  icon: const MsIcon(MsIcons.clock),
                  onPressed: () => mp.queueApply(true),
                ),
        MsButton(
          label: s.apply,
          size: MsButtonSize.sm,
          variant: who == null ? MsButtonVariant.primary : MsButtonVariant.secondary,
          icon: const MsIcon(MsIcons.upload),
          onPressed: waiting || mp.queued ? null : () => _apply(context),
        ),
      ],
    );
    final g = PixelScope.of(context);
    return MsPanel(
      raised: true,
      padding: MsPanelPadding.none,
      semanticLabel: s.changesLabel,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: g.d(12), horizontal: g.d(16)),
        child: LayoutBuilder(
          // narrow: the buttons go below, on the right; never past the edge
          builder: (context, box) => box.maxWidth < g.d(640)
              ? MsStack(
                  gap: 12,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    summary,
                    Align(alignment: Alignment.centerRight, child: actions),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: summary),
                    SizedBox(width: g.d(16)),
                    // the buttons on one row, with the space they need; the
                    // summary keeps at least 180 px (below that, they wrap
                    // among themselves)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth - g.d(196)),
                      child: actions,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
