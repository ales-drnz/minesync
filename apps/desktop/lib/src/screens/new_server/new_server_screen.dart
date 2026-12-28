// «New server» step-by-step flow (admin only): first the source, then name
// and version and server type, or modpack, or folder; recommended mods,
// one-click EULA, creation with the outcome of each step, errors with
// «Try again» from the failed step. A disabled «Next» always says what is
// missing. The «From a folder» path uploads the server folder as it is.

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import 'create_step.dart';
import 'eula_step.dart';
import 'folder_step.dart';
import 'modpack_step.dart';
import 'mods_step.dart';
import 'version_step.dart';
import 'wizard.dart';

class NewServerScreen extends StatelessWidget {
  const NewServerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.newServer;
    if (!(app.me?.admin ?? false)) {
      return ScreenBody(
        children: [MsAlert(title: s.adminOnly, tone: MsTone.stale)],
      );
    }
    final c = app.newServer;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => ScreenBody(
        children: [
          MsText(s.title, role: MsTextRole.headline),
          _Steps(c: c),
          switch (c.step) {
            NsStep.origin => _Origin(c: c),
            NsStep.version => VersionStep(c: c),
            NsStep.modpack => ModpackStep(c: c),
            NsStep.folder => FolderStep(c: c),
            NsStep.mods => ModsStep(c: c),
            NsStep.eula => EulaStep(c: c),
            NsStep.create => CreateStep(c: c),
          },
        ],
      ),
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    final steps = c.steps;
    // creation: all steps done
    final at = c.step == NsStep.create ? steps.length : steps.indexOf(c.step);
    return MsSteps(
      semanticLabel: s.stepsLabel,
      positionLabel: s.stepOf,
      current: at,
      steps: [for (final st in steps) MsStep(s.step(st.name), skipped: c.skipped(st))],
    );
  }
}

class _Origin extends StatelessWidget {
  const _Origin({required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    return MsStack(
      children: [
        MsSectionHead(s.originTitle, text: s.originIntro),
        MsRadioGroup<NsOrigin>(
          semanticLabel: s.originTitle,
          value: c.origin,
          onChanged: c.setOrigin,
          options: [
            MsRadioOption(value: NsOrigin.scratch, label: s.scratch, description: s.scratchText),
            MsRadioOption(value: NsOrigin.modpack, label: s.modpack, description: s.modpackText),
            MsRadioOption(value: NsOrigin.folder, label: s.folder, description: s.folderText),
          ],
        ),
        MsWrap(
          end: true,
          children: [WizardNav(c: c, next: c.next)],
        ),
      ],
    );
  }
}
