// A mod: version, loader, authors, description, site, licence.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show modTitle;

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import 'safe_homepage.dart';

/// Jar icon (from the hub) or the default mod icon.
class ModIcon extends StatelessWidget {
  const ModIcon({super.key, required this.space, required this.mod, this.size = 32});

  final String space;
  final ModInfo mod;
  final double size;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final side = PixelScope.of(context).d(size);
    final img = mod.icon ? app.platform.networkImage(app.api.modIconUrl(space, mod.file)) : null;
    const fallback = Center(child: MsIcon(MsIcons.mods, size: 24));
    return SizedBox(
      width: side,
      height: side,
      child: img == null
          ? fallback
          : Image(
              image: img,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.none,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

class ModDetail extends StatelessWidget {
  const ModDetail({super.key, required this.space, required this.mod, this.onClose});

  final String space;
  final ModInfo mod;

  /// Null where it takes the place of the list, which has its own way back.
  final VoidCallback? onClose;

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
    return MsPane(
      child: MsStack(
        children: [
          Row(
            spacing: PixelScope.of(context).d(16),
            children: [
              ModIcon(space: space, mod: m, size: 48),
              Expanded(
                child: MsStack(
                  gap: 0,
                  children: [
                    Semantics(
                      header: true,
                      child: MsText(modTitle(m.name ?? m.file), role: MsTextRole.titleM),
                    ),
                    MsText(
                      (m.bare
                              ? [f.size(m.size), if (m.since != null) v.sinceGen(f.gen(m.since!))]
                              : [
                                  ?m.version,
                                  if (m.loader != null) s.world.loader(m.loader!.name),
                                  if (m.mcVersion != null) s.world.minecraft(m.mcVersion),
                                ])
                          .join(', '),
                      tone: MsTextTone.secondary,
                    ),
                  ],
                ),
              ),
              if (onClose != null)
                MsButton.icon(
                  icon: MsIcons.x,
                  label: v.closeDetail,
                  variant: MsButtonVariant.text,
                  onPressed: onClose,
                ),
            ],
          ),
          if (m.bare) ...[
            MsAlert(title: v.noMetaTitle, text: v.noMetaText),
            MsFacts([
              MsFact(v.file, 'mods/${m.file}', mono: true),
              MsFact('SHA-256', hash, mono: true),
            ]),
          ] else ...[
            if (m.description != null) MsText(m.description!),
            MsFacts([
              if (m.authors.isNotEmpty) MsFact(v.authors, m.authors.join(', ')),
              if (site != null)
                MsFact.widget(
                  v.site,
                  Align(
                    alignment: Alignment.centerLeft,
                    child: MsButton(
                      label: site.host,
                      size: MsButtonSize.small,
                      icon: MsIcons.globe,
                      semanticLabel: v.openSite(site.host),
                      onPressed: () => app.platform.openExternal(site),
                    ),
                  ),
                ),
              if (m.license != null) MsFact(v.license, m.license!),
              MsFact(v.file, m.file, mono: true),
              MsFact(v.size, f.size(m.size)),
              if (present != null) MsFact(v.presentSince, present),
            ]),
            MsText(v.modNote, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
          ],
        ],
      ),
    );
  }
}
