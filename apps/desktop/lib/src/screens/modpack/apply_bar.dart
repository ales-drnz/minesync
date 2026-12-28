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
        saving: l.info.action == 'push',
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
    final saving = space.lock?.info.action == 'push';
    switch (st) {
      case Applying(:final step, :final done, :final total, :final current):
        return Semantics(
          container: true,
          label: s.changesLabel,
          child: MsStack(
            gap: 8,
            children: [
              if (total > 0)
                MsProgress(
                  value: (done / total).clamp(0.0, 1.0),
                  label: s.applyStep(step),
                  detail: current == null ? null : s.downloading(current),
                )
              else
                LoadingNote(s.applyStep(step)),
            ],
          ),
        );
      case ApplyDone(:final n):
        return MsAlert(
          title: n == null ? s.appliedNothing : s.applied(n),
          text: s.appliedText,
          tone: MsTone.free,
          actions: [MsButton(label: context.s.actions.close, onPressed: mp.clearApply)],
        );
      case ApplyFailed(:final reason, :final error, :final mods)
          when !mp.dirty || reason != 'locked':
        return MsAlert(
          title: s.applyFailed,
          text: [
            s.applyFailedText(reason, error),
            if (mods.isNotEmpty) mods.map(modName).join(', '),
          ].join(' '),
          tone: MsTone.error,
          body: mods.any((m) => m.source == PackSource.curseforge) && mp.root != null
              ? MsWrap(
                  children: [
                    for (final m in mods)
                      if (m.source == PackSource.curseforge)
                        MsButton(
                          label: s.cfTitle(modName(m)),
                          onPressed: () => showCurseForgeDialog(
                            context,
                            m,
                            root: mp.root!,
                            loader: mp.draft!.loader,
                            mcVersion: mp.draft!.mcVersion,
                          ),
                        ),
                  ],
                )
              : null,
          actions: [
            if (mp.dirty)
              MsButton(label: context.s.actions.retry, onPressed: () => _apply(context)),
            MsButton(label: context.s.actions.close, onPressed: mp.clearApply),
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
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: s.changesLabel,
      child: MsChangeBar(
        count: mp.changeCount,
        title: s.changes(mp.changeCount),
        text: '${[if (waiting) s.waitingModrinth, ...lines].join(', ')}. $note',
        // «Cancel» then the main action, as in the dialogs
        actions: [
          MsButton(label: s.discard, size: MsButtonSize.medium, onPressed: mp.discard),
          if (who != null)
            mp.queued
                ? MsButton(
                    label: s.unqueue,
                    size: MsButtonSize.medium,
                    onPressed: () => mp.queueApply(false),
                  )
                : MsButton(
                    label: s.applyWhen(who, saving: saving),
                    size: MsButtonSize.medium,
                    variant: MsButtonVariant.primary,
                    icon: MsIcons.clock,
                    onPressed: () => mp.queueApply(true),
                  ),
          MsButton(
            label: s.apply,
            size: MsButtonSize.medium,
            variant: who == null ? MsButtonVariant.primary : MsButtonVariant.tonal,
            icon: MsIcons.upload,
            onPressed: waiting || mp.queued ? null : () => _apply(context),
          ),
        ],
      ),
    );
  }
}
