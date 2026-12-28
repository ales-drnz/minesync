// Creation: the outcome of each task, the error, the server ready.

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import 'wizard.dart';

class CreateStep extends StatelessWidget {
  const CreateStep({required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    final app = AppStateScope.of(context);
    final name = c.name.trim();
    if (c.done) {
      final id = c.created!.id;
      return MsStack(
        gap: 8,
        children: [
          MsSectionHead(s.readyTitle(name)),
          MsStack(
            gap: 12,
            children: [
              MsText(s.readyText),
              MsFacts([if (c.folder != null) MsFact(s.onPc, app.displayPath(c.folder!))]),
            ],
          ),
          MsWrap(
            end: true,
            children: [
              MsButton(
                label: s.addMods,
                icon: MsIcons.mods,
                onPressed: () => leaveWizard(context, c, ModpackRoute(id)),
              ),
              MsButton(
                label: s.goToServer,
                variant: MsButtonVariant.primary,
                icon: MsIcons.server,
                onPressed: () => leaveWizard(context, c, ServerRoute(id)),
              ),
            ],
          ),
        ],
      );
    }
    final failed = c.failed;
    final hubTouched = c.created != null;
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(failed == null ? s.creating(name) : s.failedTitle),
        MsStack(
          gap: 12,
          children: [
            MsText(
              failed == null ? s.creatingText : s.failedText,
              role: MsTextRole.bodyS,
              tone: MsTextTone.secondary,
            ),
            if (c.progress != null || c.progressLabel != null)
              c.progress == null
                  ? LoadingNote(c.progressLabel!)
                  : MsProgress(value: c.progress!, label: c.progressLabel ?? s.creating(name)),
            MsList(
              children: [
                for (final t in c.taskList)
                  MsListRow(
                    title: s.task(t.name),
                    meta: [if (c.tasks[t] == NsTaskState.failed) '${c.error}'],
                    leading: switch (c.tasks[t] ?? NsTaskState.pending) {
                      NsTaskState.pending => const MsIcon(MsIcons.free),
                      NsTaskState.running => const MsIcon(MsIcons.wait),
                      NsTaskState.done => const MsIcon(MsIcons.check),
                      NsTaskState.failed => const MsIcon(MsIcons.x),
                    },
                  ),
              ],
            ),
            if (failed != null && !hubTouched)
              MsAlert(title: s.nothingOnHub, text: s.nothingOnHubText(name), tone: MsTone.play),
          ],
        ),
        MsWrap(
          end: true,
          children: [
            if (failed != null) ...[
              MsButton(
                label: s.copyDetails,
                variant: MsButtonVariant.text,
                icon: MsIcons.copy,
                onPressed: () => copyText(context, '${failed.name}: ${c.error}', done: s.copied),
              ),
              MsButton(label: context.s.actions.cancel, onPressed: () => leaveWizard(context, c)),
              MsButton(
                label: context.s.actions.retry,
                variant: MsButtonVariant.primary,
                icon: MsIcons.refresh,
                onPressed: c.create,
              ),
            ],
          ],
        ),
      ],
    );
  }
}
