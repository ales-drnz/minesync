// Step: the recommended mods.

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../modpack/mod_labels.dart';
import 'wizard.dart';

class ModsStep extends StatelessWidget {
  const ModsStep({super.key, required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    final world = context.s.world;
    return WizardPage(
      c: c,
      title: s.modsTitle,
      text: s.modsIntro(loaderLabel(context, c.loader)),
      next: c.next,
      nextLabel: s.nextMods(c.chosenMods.length),
      extra: c.chosenMods.isEmpty
          ? null
          : MsButton(
              label: s.skip,
              variant: MsButtonVariant.text,
              onPressed: () {
                c.chosenMods.clear();
                c.next();
              },
            ),
      children: [
        MsList(
          semanticLabel: s.modsTitle,
          children: [
            if (c.loader == Loader.fabric)
              MsCheckbox(
                value: true,
                label: 'Fabric API',
                description: s.fabricApiText,
                onChanged: null,
              ),
            for (final m in c.recommended)
              MsCheckbox(
                value: c.chosenMods.contains(m.slug),
                label: m.name,
                description: s.modHint(m.slug),
                trailing: switch (m.side) {
                  PackSide.server => MsChip(world.serverOnly),
                  PackSide.client => MsChip(world.playersOnly),
                  PackSide.both => null,
                },
                onChanged: (v) => c.toggleMod(m.slug, v),
              ),
          ],
        ),
      ],
    );
  }
}
