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
    return MsPanel(
      title: s.modsTitle,
      foot: [
        WizardNav(
          c: c,
          next: c.next,
          nextLabel: s.nextMods(c.chosenMods.length),
          extra: [
            if (c.chosenMods.isNotEmpty)
              MsButton(
                label: s.skip,
                variant: MsButtonVariant.ghost,
                onPressed: () {
                  c.chosenMods.clear();
                  c.next();
                },
              ),
          ],
        ),
      ],
      child: MsStack(
        children: [
          MsText.small(s.modsIntro(ln), tone: MsTextTone.secondary),
          MsList(
            children: [
              for (final m in c.recommended)
                MsListRow(
                  title: m.name,
                  meta: s.modHint(m.slug),
                  trail: MsRow(
                    gap: 8,
                    wrap: false,
                    children: [
                      MsChip(switch (m.side) {
                        PackSide.client => mp.sideClient,
                        PackSide.server => mp.sideServer,
                        PackSide.both => mp.sideBoth,
                      }),
                      MsCheckbox(
                        value: c.chosenMods.contains(m.slug),
                        semanticLabel: m.name,
                        onChanged: (v) => c.toggleMod(m.slug, v),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (c.loader == Loader.fabric)
            MsAlert(title: s.fabricApi, text: s.fabricApiText, tone: MsAlertTone.info),
        ],
      ),
    );
  }
}
