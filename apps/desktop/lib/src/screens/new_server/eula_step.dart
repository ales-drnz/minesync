// Step: the summary and the EULA.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../dialogs/eula_dialog.dart';
import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../modpack/mod_labels.dart';
import 'wizard.dart';

class EulaStep extends StatelessWidget {
  const EulaStep({super.key, required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    final s = strings.newServer;
    final app = AppStateScope.of(context);
    final name = c.name.trim();
    final pack = c.imported?.pack;
    final layout = c.folderLayout;
    final (mc, loader) = switch (c.origin) {
      NsOrigin.scratch => (c.mc, [loaderLabel(context, c.loader), ?c.loaderVersion].join(' ')),
      NsOrigin.modpack => (
        pack?.mcVersion,
        pack == null ? null : [loaderLabel(context, pack.loader), ?pack.loaderVersion].join(' '),
      ),
      NsOrigin.folder => (
        layout?.mcVersion,
        layout?.loader == null ? null : strings.world.loader(layout!.loader!, layout.loaderVersion),
      ),
    };
    final mods = switch (c.origin) {
      NsOrigin.scratch => [
        if (c.loader == Loader.fabric) 'Fabric API',
        for (final m in c.recommended)
          if (c.chosenMods.contains(m.slug)) m.name,
      ].join(', '),
      NsOrigin.modpack => switch (c.split) {
        null => '${pack?.mods.length ?? 0}',
        final sp => s.modsValue(
          sp.serverCount(c.excludedUnknown),
          sp.clientCount(c.excludedUnknown),
        ),
      },
      NsOrigin.folder => strings.world.mods(c.folderMods),
    };
    return WizardPage(
      c: c,
      title: s.eulaTitle,
      text: s.eulaIntro(name),
      next: c.acceptAndCreate,
      nextLabel: s.accept,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MsSectionHead(s.summary),
            MsPane(
              child: MsFacts([
                MsFact(s.name, name),
                if (mc != null) MsFact('Minecraft', mc),
                if (loader != null) MsFact(s.loader, loader),
                MsFact(s.mods, mods.isEmpty ? s.none : mods),
                if (c.origin == NsOrigin.scratch) MsFact(s.memory, s.gb(c.memoryGb)),
              ]),
            ),
          ],
        ),
        MsStack(
          children: [
            MsText(s.eulaText),
            MsWrap(
              children: [
                MsButton(
                  label: s.eulaRead,
                  icon: MsIcons.globe,
                  onPressed: () => unawaited(app.modpackEnv.tools.openUrl(minecraftEulaUrl)),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
