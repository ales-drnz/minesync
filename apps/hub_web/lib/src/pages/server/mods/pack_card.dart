// «Players pack» card of the Mods tab: the .mrpack and the ZIP of
// the mods only from the hub endpoints, the generation they are made from, how
// to use them (MineSync app, Prism, official launcher), the mods to download by
// hand (CurseForge), the vanilla server. Same for members and admins:
// downloading needs no permissions; the admin also reads where mods are
// changed.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../widgets/copy_value.dart';
import 'safe_homepage.dart';

class PackCard extends StatelessWidget {
  const PackCard({super.key, required this.space, required this.pack});

  final SpaceSummary space;
  final ClientPack pack;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final v = s.pack;
    final f = s.fmt;
    final address = space.dnsName ?? space.name;
    if (!pack.available) {
      final w = space.world;
      final vanilla = w == null || w.loader == null || w.loader == Loader.vanilla;
      return MsStack(
        children: [
          MsSectionHead(v.noPackTitle),
          MsText(
            vanilla ? v.vanillaText(space.name, w?.mcVersion ?? '?', address) : v.notManagedText,
          ),
          if (vanilla && space.dnsName != null)
            CopyValue(
              value: space.dnsName!,
              copyLabel: s.actions.copyAddress,
              role: MsTextRole.address,
            ),
        ],
      );
    }
    final loader = context.s.world.loader((pack.loader ?? Loader.vanilla).name, pack.loaderVersion);
    final mc = pack.mcVersion ?? '?';
    final players = pack.required + pack.optional;
    final missing = pack.missing;
    Widget guide(String title, List<String> steps, {Widget? chip}) => MsStack(
      gap: 8,
      children: [
        MsWrap(
          children: [
            MsText(title, role: MsTextRole.label),
            ?chip,
          ],
        ),
        for (final t in steps) MsText(t),
      ],
    );
    List<String> numbered(List<String> steps) => [
      for (final (i, t) in steps.indexed) '${i + 1}. $t',
    ];
    final pages = [
      for (final m in missing)
        if (safeHomepage(m.pageUrl) case final url?)
          MsButton(
            label: v.openPage(m.name ?? m.file),
            icon: MsIcons.globe,
            onPressed: () => app.platform.openExternal(url),
          ),
    ];
    return MsStack(
      children: [
        MsSectionHead(v.title, text: v.updated(pack.n)),
        MsText(v.intro(space.name, loader, mc, players)),
        MsWrap(
          gap: 12,
          children: [
            if (pack.fileName != null)
              MsButton(
                label: v.download(pack.fileName!),
                variant: MsButtonVariant.primary,
                icon: MsIcons.download,
                onPressed: () =>
                    app.platform.download(app.api.packUrl(space.id), filename: pack.fileName),
              ),
            if (pack.modsZipName != null)
              MsButton(
                label: v.modsZip(f.size(pack.modsZipSize ?? 0)),
                size: MsButtonSize.large,
                icon: MsIcons.download,
                onPressed: () => app.platform.download(
                  app.api.packModsUrl(space.id),
                  filename: pack.modsZipName,
                ),
              ),
          ],
        ),
        if (pack.size != null)
          MsText(
            v.mrpackHint(f.size(pack.size!)),
            role: MsTextRole.bodyS,
            tone: MsTextTone.secondary,
          ),
        if (missing.isNotEmpty)
          MsAlert(
            title: v.missingTitle(missing.length),
            text: v.missingText(missing.map((m) => m.name ?? m.file).join(', ')),
            tone: MsTone.stale,
            // a notice has room for two buttons beside its text
            actions: pages.length > 2 ? const [] : pages,
            body: pages.length > 2 ? MsWrap(children: pages) : null,
          ),
        MsColumns(
          minWidth: 240,
          children: [
            (
              1,
              guide(v.withApp, [
                v.withAppText(space.name),
              ], chip: MsChip(v.recommended, tone: MsChipTone.good)),
            ),
            (1, guide(v.withPrism, numbered([v.prism1, v.prism2, v.prism3(address)]))),
            (
              1,
              guide(v.withOfficial, numbered([v.official1(loader, mc), v.official2, v.official3])),
            ),
          ],
        ),
        MsAlert(title: v.youLaunch, text: v.youLaunchText, tone: MsTone.play, icon: MsIcons.info),
        if (app.isAdmin) MsText(v.adminNote, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
      ],
    );
  }
}
