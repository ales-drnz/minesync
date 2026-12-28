// Step: the recommended mods.

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../modpack/mod_labels.dart';
import 'wizard.dart';

class ModsStep extends StatelessWidget {
  const ModsStep({required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    final mp = context.s.modpack;
    final ln = loaderLabel(context, c.loader);
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(s.modsTitle),
        MsStack(
          children: [
            MsText(s.modsIntro(ln), role: MsTextRole.bodyS, tone: MsTextTone.secondary),
            MsList(
              children: [
                for (final m in c.recommended)
                  MsCheckbox(
                    value: c.chosenMods.contains(m.slug),
                    label: m.name,
                    description: s.modHint(m.slug),
                    trailing: MsChip(switch (m.side) {
                      PackSide.client => mp.sideClient,
                      PackSide.server => mp.sideServer,
                      PackSide.both => mp.sideBoth,
                    }),
                    onChanged: (v) => c.toggleMod(m.slug, v),
                  ),
              ],
            ),
            if (c.loader == Loader.fabric)
              MsAlert(title: s.fabricApi, text: s.fabricApiText, tone: MsTone.play),
          ],
        ),
        MsWrap(
          end: true,
          children: [
            WizardNav(
              c: c,
              next: c.next,
              nextLabel: s.nextMods(c.chosenMods.length),
              extra: [
                if (c.chosenMods.isNotEmpty)
                  MsButton(
                    label: s.skip,
                    variant: MsButtonVariant.text,
                    onPressed: () {
                      c.chosenMods.clear();
                      c.next();
                    },
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
