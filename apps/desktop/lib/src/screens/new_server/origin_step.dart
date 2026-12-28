// Step: where the server comes from.

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import 'wizard.dart';

class OriginStep extends StatelessWidget {
  const OriginStep({super.key, required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    return WizardPage(
      c: c,
      title: s.originTitle,
      text: s.originIntro,
      next: c.next,
      children: [
        MsList(
          semanticLabel: s.originTitle,
          children: [
            for (final (origin, icon, title, text) in [
              (NsOrigin.scratch, MsIcons.plus, s.scratch, s.scratchText),
              (NsOrigin.modpack, MsIcons.mods, s.modpack, s.modpackText),
              (NsOrigin.folder, MsIcons.folder, s.folder, s.folderText),
            ])
              MsRowBox(
                autofocus: c.origin == origin,
                selected: c.origin == origin,
                onPressed: () => c.setOrigin(origin),
                padding: const EdgeInsets.all(20),
                wrapSemantics: (child) => Semantics(
                  inMutuallyExclusiveGroup: true,
                  checked: c.origin == origin,
                  label: '$title, $text',
                  child: child,
                ),
                child: ExcludeSemantics(
                  child: Row(
                    spacing: PixelScope.of(context).d(20),
                    children: [
                      MsIcon(icon, size: 32),
                      Expanded(
                        child: MsStack(
                          gap: 0,
                          children: [
                            MsText(title, role: MsTextRole.titleS),
                            MsText(text, tone: MsTextTone.secondary),
                          ],
                        ),
                      ),
                      if (c.origin == origin) const MsIcon(MsIcons.check),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
