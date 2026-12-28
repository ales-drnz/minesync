// «New server», step by step (admin only): the source, then name and version,
// or modpack, or folder; the recommended mods, the EULA, and the creation with
// the outcome of each task and «Try again» from the one that failed.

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
import 'origin_step.dart';
import 'version_step.dart';

class NewServerScreen extends StatelessWidget {
  const NewServerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.newServer;
    if (!(app.me?.admin ?? false)) {
      return ScreenBody(
        children: [
          MsPageHead(title: s.title),
          MsEmptyState(icon: MsIcons.lock, title: s.adminOnly),
        ],
      );
    }
    final c = app.newServer;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => switch (c.step) {
        NsStep.origin => OriginStep(c: c),
        NsStep.version => VersionStep(c: c),
        NsStep.modpack => ModpackStep(c: c),
        NsStep.folder => FolderStep(c: c),
        NsStep.mods => ModsStep(c: c),
        NsStep.eula => EulaStep(c: c),
        NsStep.create => CreateStep(c: c),
      },
    );
  }
}
