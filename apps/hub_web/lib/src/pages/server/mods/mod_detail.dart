// Detail of a mod: version, loader, authors, description, site, licence.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import 'safe_homepage.dart';

String modTitle(ModInfo m) => m.name ?? m.file.replaceAll(RegExp(r'\.jar$'), '');

/// Jar icon (from the hub) or the default mod icon.
class ModIcon extends StatelessWidget {
  const ModIcon({super.key, required this.space, required this.mod, this.size = 32});

  final String space;
  final ModInfo mod;
  final double size;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final g = PixelScope.of(context);
    final fallback = MsIcon(MsIcons.mods, size: size - 8);
    final img = mod.icon ? app.platform.networkImage(app.api.modIconUrl(space, mod.file)) : null;
    return SizedBox(
      width: g.d(size),
      height: g.d(size),
      child: MsSlot.square(
        side: size,
        child: Center(
          child: img == null
              ? fallback
              : Image(
                  image: img,
                  width: g.d(size - 8),
                  height: g.d(size - 8),
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.none,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}

class ModDetail extends StatelessWidget {
  const ModDetail({super.key, required this.space, required this.mod, required this.onClose});

  final String space;
  final ModInfo mod;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final v = s.server;
    final f = s.fmt;
    final m = mod;
    final site = safeHomepage(m.homepage);
    final present = m.since == null
        ? null
        : [
            f.gen(m.since!),
            if (m.updated != null && m.updated != m.since) v.updatedIn(f.gen(m.updated!)),
          ].join(', ');
    final hash = m.h.length > 8 ? '${m.h.substring(0, 4)}…${m.h.substring(m.h.length - 4)}' : m.h;
    final Widget body;
    if (m.bare) {
      body = MsStack(
        gap: 16,
        children: [
          Row(
            children: [
              ModIcon(space: space, mod: m, size: 48),
              const PixelGap(16, 0),
              Expanded(
                child: MsStack(
                  gap: 4,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MsText.h3(m.file),
                    MsCompact(
                      child: MsRow(
                        gap: 8,
                        children: [
                          MsChip(f.size(m.size)),
                          if (m.since != null) MsChip(v.sinceGen(f.gen(m.since!))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          MsEmptyState(title: v.noMetaTitle, text: v.noMetaText),
          MsFacts([
            MsFact(v.file, 'mods/${m.file}', child: MsText.mono('mods/${m.file}', weight: 600)),
            MsFact('SHA-256', hash, child: MsText.mono(hash, weight: 600)),
          ]),
        ],
      );
    } else {
      body = MsStack(
        gap: 16,
        children: [
          Row(
            children: [
              ModIcon(space: space, mod: m, size: 48),
              const PixelGap(16, 0),
              Expanded(
                child: MsStack(
                  gap: 4,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MsText.h3(modTitle(m)),
                    MsCompact(
                      child: MsRow(
                        gap: 8,
                        children: [
                          if (m.version != null) MsChip(m.version!, tone: MsChipTone.accent),
                          if (m.loader != null) MsChip(context.s.world.loader(m.loader!.name)),
                          if (m.mcVersion != null) MsChip('MC ${m.mcVersion}'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (m.description != null) MsText(m.description!),
          MsFacts([
            if (m.authors.isNotEmpty) MsFact(v.authors, m.authors.join(', ')),
            if (site != null)
              MsFact(
                v.site,
                site.toString(),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: MsButton(
                    label: site.host,
                    size: MsButtonSize.sm,
                    variant: MsButtonVariant.ghost,
                    icon: const MsIcon(MsIcons.globe),
                    semanticLabel: v.openSite(site.host),
                    onPressed: () => app.platform.openExternal(site),
                  ),
                ),
              ),
            if (m.license != null) MsFact(v.license, m.license!),
            MsFact(v.file, m.file, child: MsText.mono(m.file, weight: 600)),
            MsFact(v.size, f.size(m.size)),
            if (present != null) MsFact(v.presentSince, present),
          ]),
          MsSlot(child: MsText.small(v.modNote, tone: MsTextTone.secondary)),
        ],
      );
    }
    return MsPanel(
      title: v.detailTitle,
      semanticLabel: v.detailOf(modTitle(m)),
      actions: [
        MsButton.icon(
          icon: const MsIcon(MsIcons.x),
          semanticLabel: v.closeDetail,
          size: MsButtonSize.sm,
          variant: MsButtonVariant.ghost,
          onPressed: onClose,
        ),
      ],
      child: body,
    );
  }
}
