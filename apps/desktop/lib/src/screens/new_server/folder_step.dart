// Step: the server folder already on this PC.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import 'wizard.dart';

class FolderStep extends StatefulWidget {
  const FolderStep({required this.c});
  final NewServerController c;

  @override
  State<FolderStep> createState() => _FolderState();
}

class _FolderState extends State<FolderStep> {
  late final _path = TextEditingController(text: widget.c.folderPath);

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    final h = context.s.home;
    final app = AppStateScope.of(context);
    final c = widget.c;
    final l = c.folderLayout;
    final why = l == null || c.folderError != null
        ? s.needFolder
        : c.nameError != null
        ? s.needName
        : null;
    final next = why == null ? c.next : null;
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(s.folderTitle),
        MsStack(
          children: [
            MsText(s.folderIntro, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
            MsFieldNotes(
              label: s.profile,
              help: c.profile == Profile.minecraft ? h.nsMinecraftHint : h.nsGenericHint,
              child: MsSegmented<Profile>(
                semanticLabel: s.profile,
                value: c.profile,
                segments: [
                  MsSegment(
                    value: Profile.minecraft,
                    label: context.s.world.profile(Profile.minecraft),
                  ),
                  MsSegment(
                    value: Profile.generic,
                    label: context.s.world.profile(Profile.generic),
                  ),
                ],
                onChanged: c.setProfile,
              ),
            ),
            MsTextInput(
              label: s.folderPath,
              error: c.folderError == null ? null : s.folderError,

              controller: _path,
              mono: true,
              autofocus: true,
              onChanged: (v) => c.folderPath = v,
              onSubmitted: (_) => c.checkFolder(),
              actions: [MsButton(label: s.check, onPressed: c.checkFolder)],
            ),
            if (l != null && c.profile == Profile.minecraft)
              MsFacts([
                baseFact(s.base, [
                  context.s.world.minecraft(l.mcVersion),
                  if (l.loader != null) context.s.world.loader(l.loader!, l.loaderVersion),
                ]),
                MsFact(s.mods, s.folderMods(c.folderMods)),
                MsFact(s.start, l.label),
              ]),
            ServerNameField(c: c, onSubmitted: next),
            if (l != null)
              MsText(
                s.folderCopy(app.displayPath(app.worldsDir)),
                role: MsTextRole.bodyS,
                tone: MsTextTone.secondary,
              ),
          ],
        ),
        MsWrap(
          end: true,
          children: [
            WizardNav(
              c: c,
              next: next,
              why: why,
              // generic folder: no EULA, «Next» creates right away
              nextLabel: c.skipped(NsStep.eula) ? s.create : null,
            ),
          ],
        ),
      ],
    );
  }
}
