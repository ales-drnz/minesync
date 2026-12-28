// Step: the EULA and the summary.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../dialogs/eula_dialog.dart';
import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../modpack/mod_labels.dart';
import 'wizard.dart';

class EulaStep extends StatelessWidget {
  const EulaStep({required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    final app = AppStateScope.of(context);
    final name = c.name.trim();
    final (mc, loader, lv) = switch (c.origin) {
      NsOrigin.scratch => (c.mc, c.loader, c.loaderVersion),
      NsOrigin.modpack => (
        c.imported?.pack.mcVersion,
        c.imported?.pack.loader,
        c.imported?.pack.loaderVersion,
      ),
      NsOrigin.folder => (c.folderLayout?.mcVersion, null, c.folderLayout?.loaderVersion),
    };
    final mods = switch (c.origin) {
      NsOrigin.scratch => [
        if (c.loader == Loader.fabric) 'Fabric API',
        for (final m in c.recommended)
          if (c.chosenMods.contains(m.slug)) m.name,
      ].join(', '),
      NsOrigin.modpack => () {
        final sp = c.split;
        if (sp == null) return '${c.imported?.pack.mods.length ?? 0}';
        final ex = c.excludedUnknown;
        return s.modsValue(sp.serverCount(ex), sp.clientCount(ex));
      }(),
      NsOrigin.folder => '${c.folderMods}',
    };
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(s.eulaTitle),
        MsStack(
          children: [
            MsText(s.eulaIntro(name), strong: true),
            MsText(s.eulaText),
            MsWrap(
              gap: 12,
              children: [
                MsButton(
                  label: s.eulaRead,
                  variant: MsButtonVariant.text,
                  icon: MsIcons.globe,
                  onPressed: () => unawaited(app.modpackEnv.tools.openUrl(minecraftEulaUrl)),
                ),
              ],
            ),
            MsText(s.summary, strong: true),
            MsFacts([
              MsFact(s.name, name),
              baseFact(s.base, [
                [if (loader != null) loaderLabel(context, loader), ?lv].join(' '),
                if (mc != null) 'Minecraft $mc',
              ]),
              MsFact(s.mods, mods.isEmpty ? s.none : mods),
              if (c.origin == NsOrigin.scratch) MsFact(s.memory, s.gb(c.memoryGb)),
            ]),
          ],
        ),
        MsWrap(
          end: true,
          children: [WizardNav(c: c, next: c.acceptAndCreate, nextLabel: s.accept)],
        ),
      ],
    );
  }
}
