// Step: the server folder already on this PC.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import 'wizard.dart';

class FolderStep extends StatefulWidget {
  const FolderStep({super.key, required this.c});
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
    final strings = context.s;
    final s = strings.newServer;
    final app = AppStateScope.of(context);
    final c = widget.c;
    final l = c.folderLayout;
    final why = l == null || c.folderError != null
        ? s.needFolder
        : c.nameError != null
        ? s.needName
        : null;
    final next = why == null ? c.next : null;
    return WizardPage(
      c: c,
      title: s.folderTitle,
      text: s.folderIntro,
      next: next,
      why: why,
      // generic folder: no EULA, «Next» creates right away
      nextLabel: c.skipped(NsStep.eula) ? s.create : null,
      children: [
        MsFieldNotes(
          label: s.profile,
          help: c.profile == Profile.minecraft
              ? strings.home.nsMinecraftHint
              : strings.home.nsGenericHint,
          child: MsSegmented<Profile>(
            semanticLabel: s.profile,
            value: c.profile,
            segments: [
              for (final p in [Profile.minecraft, Profile.generic])
                MsSegment(value: p, label: strings.world.profile(p)),
            ],
            onChanged: c.setProfile,
          ),
        ),
        MsTextInput(
          label: s.folderPath,
          error: c.folderError == null ? null : s.folderError,
          icon: MsIcons.folder,
          controller: _path,
          mono: true,
          autofocus: true,
          onChanged: (v) => c.folderPath = v,
          onSubmitted: (_) => c.checkFolder(),
          actions: [
            // the main button until the folder is found, then it is «Next»
            MsButton(
              label: s.check,
              variant: next == null ? MsButtonVariant.primary : MsButtonVariant.tonal,
              size: MsButtonSize.medium,
              onPressed: c.checkFolder,
            ),
          ],
        ),
        if (l != null) ...[
          if (c.profile == Profile.minecraft)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MsSectionHead(s.found),
                MsPane(
                  child: MsFacts([
                    if (l.mcVersion != null) MsFact('Minecraft', l.mcVersion),
                    if (l.loader != null)
                      MsFact(s.loader, strings.world.loader(l.loader!, l.loaderVersion)),
                    MsFact(s.mods, strings.world.mods(c.folderMods)),
                    MsFact(s.start, l.label),
                  ]),
                ),
              ],
            ),
          ServerNameField(c: c, onSubmitted: next),
          MsText(s.folderCopy(app.displayPath(app.worldsDir)), tone: MsTextTone.secondary),
        ],
      ],
    );
  }
}
