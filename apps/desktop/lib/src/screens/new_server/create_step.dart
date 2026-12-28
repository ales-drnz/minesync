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
      return MsPanel(
        title: s.readyTitle(name),
        foot: [
          MsButton(
            label: s.addMods,
            icon: const MsIcon(MsIcons.mods),
            onPressed: () => leaveWizard(context, c, ModpackRoute(id)),
          ),
          MsButton(
            label: s.goToServer,
            variant: MsButtonVariant.primary,
            icon: const MsIcon(MsIcons.server),
            onPressed: () => leaveWizard(context, c, ServerRoute(id)),
          ),
        ],
        child: MsStack(
          gap: 12,
          children: [
            MsText(s.readyText),
            MsFacts([if (c.folder != null) MsFact(s.onPc, app.displayPath(c.folder!))]),
          ],
        ),
      );
    }
    final failed = c.failed;
    final hubTouched = c.created != null;
    return MsPanel(
      title: failed == null ? s.creating(name) : s.failedTitle,
      foot: [
        if (failed != null) ...[
          MsButton(
            label: s.copyDetails,
            variant: MsButtonVariant.ghost,
            icon: const MsIcon(MsIcons.copy),
            onPressed: () => copyText(context, '${failed.name}: ${c.error}', s.copied),
          ),
          MsButton(label: context.s.actions.cancel, onPressed: () => leaveWizard(context, c)),
          MsButton(
            label: context.s.actions.retry,
            variant: MsButtonVariant.primary,
            icon: const MsIcon(MsIcons.refresh),
            onPressed: c.create,
          ),
        ],
      ],
      child: MsStack(
        gap: 12,
        children: [
          MsText.small(failed == null ? s.creatingText : s.failedText, tone: MsTextTone.secondary),
          if (c.progress != null || c.progressLabel != null)
            MsStack(
              gap: 4,
              children: [
                MsProgress(value: c.progress),
                if (c.progressLabel != null)
                  MsText.small(c.progressLabel!, tone: MsTextTone.secondary),
              ],
            ),
          MsList(
            children: [
              for (final t in c.taskList)
                MsListRow(
                  title: s.task(t.name),
                  meta: c.tasks[t] == NsTaskState.failed ? '${c.error}' : null,
                  lead: switch (c.tasks[t] ?? NsTaskState.pending) {
                    NsTaskState.pending => const MsIcon(MsIcons.clock),
                    NsTaskState.running => const MsSpinner(),
                    NsTaskState.done => const MsIcon(MsIcons.check),
                    NsTaskState.failed => const MsIcon(MsIcons.x),
                  },
                ),
            ],
          ),
          if (failed != null && !hubTouched)
            MsAlert(title: s.nothingOnHub, text: s.nothingOnHubText(name), tone: MsAlertTone.info),
        ],
      ),
    );
  }
}
