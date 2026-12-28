// What the players need: the .mrpack for Prism and the zip of the mods for the
// official launcher, from the hub endpoints, and the mods to download by hand
// (CurseForge). The same for members and admins: downloading needs no
// permissions.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show breakable;

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/feedback.dart';
import 'safe_homepage.dart';

/// Nothing to install: only the address to join.
class VanillaState extends StatelessWidget {
  const VanillaState({super.key, required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final address = space.dnsName;
    return MsEmptyState(
      icon: MsIcons.mods,
      title: s.pack.vanillaTitle,
      text: s.pack.vanillaText(
        s.world.minecraft(space.world?.mcVersion),
        breakable(address ?? space.name),
      ),
      action: address == null
          ? null
          : MsButton(
              label: s.actions.copyAddress,
              icon: MsIcons.copy,
              onPressed: () => copyToClipboard(context, address),
            ),
    );
  }
}

class PackView extends StatelessWidget {
  const PackView({super.key, required this.space, required this.pack});

  final SpaceSummary space;
  final ClientPack pack;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final v = s.pack;
    final f = s.fmt;
    if (!pack.available) {
      return MsEmptyState(icon: MsIcons.mods, title: v.notManagedTitle, text: v.notManagedText);
    }
    final loader = s.world.loader((pack.loader ?? Loader.vanilla).name, pack.loaderVersion);
    final mc = pack.mcVersion ?? '?';
    final missing = pack.missing;
    final pages = [
      for (final m in missing)
        if (safeHomepage(m.pageUrl) case final url?)
          MsButton(
            label: v.openPage(m.name ?? m.file),
            icon: MsIcons.globe,
            onPressed: () => app.platform.openExternal(url),
          ),
    ];
    // beside a chip a large title would break inside a word
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.4;
    Widget way(String title, List<String> steps, {Widget? mark, Widget? download}) => MsStack(
      gap: 0,
      children: [
        MsSectionHead(title, trailing: large ? null : mark),
        MsPane(
          child: MsStack(
            children: [
              if (large && mark != null) MsWrap(children: [mark]),
              MsStack(
                gap: 4,
                children: [
                  for (final (i, t) in steps.indexed)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: PixelScope.of(context).d(8),
                      children: [
                        MsText('${i + 1}.', tone: MsTextTone.secondary),
                        Expanded(child: MsText(t)),
                      ],
                    ),
                ],
              ),
              if (download != null)
                Align(alignment: AlignmentDirectional.centerStart, child: download),
            ],
          ),
        ),
      ],
    );
    return MsStack(
      gap: 24,
      children: [
        MsText(
          '${v.intro(space.name, loader, mc, pack.required + pack.optional)} ${v.updated(pack.n)}',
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
        MsAlert(
          tone: MsTone.play,
          icon: MsIcons.info,
          title: v.withApp,
          text: v.withAppText(space.name),
        ),
        MsColumns(
          children: [
            (
              1,
              way(
                v.prismTitle,
                [v.prism1, v.prism2, v.prism3(breakable(space.dnsName ?? space.name))],
                mark: MsChip(v.recommended, tone: MsChipTone.good),
                download: pack.fileName == null
                    ? null
                    : MsButton(
                        label: v.mrpack(f.size(pack.size ?? 0)),
                        variant: MsButtonVariant.primary,
                        icon: MsIcons.download,
                        onPressed: () => app.platform.download(
                          app.api.packUrl(space.id),
                          filename: pack.fileName,
                        ),
                      ),
              ),
            ),
            (
              1,
              way(
                v.officialTitle,
                [v.official1(loader, mc), v.official2, v.official3],
                download: pack.modsZipName == null
                    ? null
                    : MsButton(
                        label: v.modsZip(f.size(pack.modsZipSize ?? 0)),
                        size: MsButtonSize.large,
                        icon: MsIcons.download,
                        onPressed: () => app.platform.download(
                          app.api.packModsUrl(space.id),
                          filename: pack.modsZipName,
                        ),
                      ),
              ),
            ),
          ],
        ),
        MsText(v.youLaunchText, tone: MsTextTone.secondary),
      ],
    );
  }
}
