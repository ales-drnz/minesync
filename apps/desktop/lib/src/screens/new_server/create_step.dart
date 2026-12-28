// Creation: the outcome of each task, the error, the server ready.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import '../errors.dart';
import '../start_play.dart';
import 'wizard.dart';

class CreateStep extends StatelessWidget {
  const CreateStep({super.key, required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    if (c.done) return _Ready(c: c);
    final strings = context.s;
    final s = strings.newServer;
    final name = c.name.trim();
    final failed = c.failed;
    final tasks = c.taskList;
    final colors = MsTheme.colorsOf(context);
    NsTaskState stateOf(NsTask t) => c.tasks[t] ?? NsTaskState.pending;
    final body = ScreenBody(
      key: ValueKey(c.step),
      children: [
        MsPageHead(
          title: failed == null ? s.creating(name) : name,
          text: failed == null ? s.creatingText : null,
        ),
        if (failed == null)
          MsSlab(
            colors: MsSlabColors.of(colors, MsTone.play),
            child: MsStack(
              gap: 24,
              children: [
                if (c.progress case final value?)
                  MsProgress(value: value, label: c.progressLabel ?? s.creating(name))
                else if (c.progressLabel case final label?)
                  LoadingNote(label),
                MsSteps(
                  semanticLabel: s.stepsLabel,
                  positionLabel: s.stepOf,
                  current: tasks.where((t) => stateOf(t) == NsTaskState.done).length,
                  steps: [for (final t in tasks) MsStep(s.taskShort(t.name))],
                ),
              ],
            ),
          )
        else
          MsAlert(
            tone: MsTone.error,
            title: s.failedTitle,
            text: errorText(strings, c.error!),
            body: MsText(c.created == null ? s.nothingOnHub(name) : s.failedText),
            actions: [
              MsButton(
                label: s.copyDetails,
                icon: MsIcons.copy,
                onPressed: () => copyText(context, '${failed.name}: ${c.error}', done: s.copied),
              ),
              MsButton(
                label: strings.actions.retry,
                variant: MsButtonVariant.primary,
                icon: MsIcons.refresh,
                onPressed: c.create,
              ),
            ],
          ),
        MsList(
          children: [
            for (final t in tasks)
              MsListRow(
                title: s.task(t.name),
                leading: switch (stateOf(t)) {
                  NsTaskState.pending => const MsIcon(MsIcons.clock),
                  NsTaskState.running => const MsIcon(MsIcons.download),
                  NsTaskState.done => MsIcon(MsIcons.check, color: colors.free),
                  NsTaskState.failed => MsIcon(MsIcons.x, color: colors.error),
                },
                trailing: switch (stateOf(t)) {
                  NsTaskState.done => MsText(s.taskDone, tone: MsTextTone.secondary),
                  NsTaskState.failed => MsText(s.taskFailed, tone: MsTextTone.secondary),
                  _ => null,
                },
              ),
          ],
        ),
      ],
    );
    if (failed == null) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: body),
        WizardFooter(onCancel: () => leaveWizard(context, c)),
      ],
    );
  }
}

/// The server just created, as on its page, with what can be done now.
class _Ready extends StatelessWidget {
  const _Ready({required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    final s = strings.newServer;
    final app = AppStateScope.of(context);
    final id = c.created!.id;
    final sp = app.space(id) ?? c.created!;
    Future<void> play() async {
      await leaveWizard(context, c, ServerRoute(id));
      await startPlay(app, id);
    }

    return ScreenBody(
      children: [
        ServerHero(
          space: sp,
          me: app.me,
          image: serverIcon(app, sp),
          title: s.readyTitle(c.name.trim()),
          text: s.readyText,
          note: c.folder == null ? '' : s.onPc(app.displayPath(c.folder!)),
          actions: [
            MsButton(
              label: s.goToServer,
              icon: MsIcons.server,
              onPressed: () => leaveWizard(context, c, ServerRoute(id)),
            ),
            if (sp.profile != Profile.generic)
              MsButton(
                label: s.addMods,
                icon: MsIcons.mods,
                onPressed: () => leaveWizard(context, c, ModpackRoute(id)),
              ),
            MsKey(
              label: strings.actions.play,
              large: true,
              onPressed: app.connection == Connection.online ? () => unawaited(play()) : null,
            ),
          ],
        ),
      ],
    );
  }
}
