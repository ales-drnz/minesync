// A modpack in the list.

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../modpack/mod_labels.dart';
import 'pack_icon.dart';

/// A catalog row: icon, title, author, short description, downloads, loader
/// and latest Minecraft version.
class PackRow extends StatelessWidget {
  const PackRow({super.key, required this.hit, this.selected = false, this.onTap});

  final MrSearchHit hit;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = context.s.packBrowser;
    return MsCard(
      selected: selected,
      onTap: onTap,
      semanticLabel: hit.title,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PackIcon(url: hit.iconUrl, seed: hit.slug, size: 56),
          const PixelGap(12, 0),
          Expanded(
            child: MsStack(
              gap: 4,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: MsText.rich([
                        MsSpan(hit.title, strong: true),
                        if (hit.author.isNotEmpty) MsSpan('  ${s.by(hit.author)}'),
                      ], maxLines: 1),
                    ),
                    if (hit.serverSide == MrEnv.unsupported) ...[
                      const PixelGap(8, 0),
                      MsChip(s.clientOnlyChip, tone: MsChipTone.accent),
                    ],
                  ],
                ),
                if (hit.description.isNotEmpty)
                  MsText.small(
                    decodeHtmlEntities(hit.description),
                    tone: MsTextTone.secondary,
                    maxLines: 2,
                  ),
                packMeta(context, hit),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Row of a modpack's data: downloads, loader, latest Minecraft version and
/// «players only».
Widget packMeta(BuildContext context, MrSearchHit hit) {
  final s = context.s.packBrowser;
  final mc = latestMc(hit.gameVersions);
  final parts = [
    s.downloads(hit.downloads),
    for (final l in hitLoaders(hit)) loaderLabel(context, l),
    if (mc != null) 'Minecraft $mc',
  ];
  return MsMeta(parts);
}

class PackRowSkeleton extends StatelessWidget {
  const PackRowSkeleton();

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: g.d(12)),
      child: MsCard(
        kind: MsCardKind.static,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox.square(dimension: g.d(56), child: const MsSkeleton(height: 56)),
            const PixelGap(12, 0),
            const Expanded(
              child: MsStack(
                gap: 8,
                children: [
                  MsSkeleton(widthFactor: .5, height: 16),
                  MsSkeleton(height: 12),
                  MsSkeleton(widthFactor: .7, height: 12),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
