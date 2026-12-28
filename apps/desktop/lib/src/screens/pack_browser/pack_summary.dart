// The chosen modpack, split between server and players.

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../modpack/mod_labels.dart';
import 'pack_icon.dart';

/// The chosen modpack, its bases and the split between server and players.
class PackSummary extends StatefulWidget {
  const PackSummary({super.key, required this.c, this.initiallyOpen = false});
  final NewServerController c;

  /// Mod list already open (for previews).
  final bool initiallyOpen;

  @override
  State<PackSummary> createState() => _PackSummaryState();
}

class _PackSummaryState extends State<PackSummary> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final s = context.s.packBrowser;
    final ns = context.s.newServer;
    final c = widget.c;
    final imp = c.imported!;
    final sp = c.split;
    final h = c.packChosen;
    final v = c.packVersion;
    final ex = c.excludedUnknown;
    final base = [
      v?.versionNumber ?? imp.index.versionId,
      [loaderLabel(context, imp.pack.loader), ?imp.pack.loaderVersion].join(' '),
      'Minecraft ${imp.pack.mcVersion}',
    ];
    return MsStack(
      gap: 16,
      children: [
        MsPane(
          padding: 16,
          child: MsSplitRow(
            start: Row(
              children: [
                PackIcon(url: h?.iconUrl, seed: h?.slug ?? imp.index.name, size: 64),
                const PixelGap(16, 0),
                Expanded(
                  child: MsStack(
                    gap: 4,
                    children: [
                      MsText(s.chosenTitle, role: MsTextRole.label, tone: MsTextTone.secondary),
                      MsText(h?.title ?? imp.index.name, role: MsTextRole.titleS, maxLines: 1),
                      MsText(base.join(', '), role: MsTextRole.bodyS, tone: MsTextTone.secondary),
                    ],
                  ),
                ),
              ],
            ),
            end: MsButton(label: s.change, icon: MsIcons.refresh, onPressed: c.changePack),
          ),
        ),
        if (sp == null)
          MsFacts([MsFact(ns.mods, '${imp.pack.mods.length}')])
        else ...[
          MsAlert(
            title: s.splitTitle(sp.serverCount(ex), sp.clientCount(ex)),
            text: c.packClientOnly ? s.splitWhyClientOnly : s.splitWhy,
            icon: MsIcons.mods,
            tone: MsTone.play,
            actions: [
              MsButton(
                label: _open ? s.hideList : s.showList,
                icon: _open ? MsIcons.chevDown : MsIcons.chev,
                onPressed: () => setState(() => _open = !_open),
              ),
            ],
          ),
          if (_open)
            MsColumns(
              minWidth: 300,
              children: [
                (1, _side(context, s.onServer, sp.onServer)),
                (1, _side(context, s.clientOnly, sp.clientOnly)),
              ],
            ),
          if (sp.unknown.isNotEmpty) ...[
            MsAlert(
              title: s.unknownTitle(sp.unknown.length),
              text: s.unknownText,
              tone: MsTone.stale,
            ),
            MsList(
              children: [
                for (final e in sp.unknown)
                  MsCheckbox(
                    value: !ex.contains(e.key),
                    label: e.name,
                    description: [s.keepOnServer, if (e.name != e.mod.file) e.mod.file].join(', '),
                    onChanged: (on) => c.keepUnknownOnServer(e.key, on),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  Widget _side(BuildContext context, String title, List<SplitEntry> list) {
    final s = context.s.packBrowser;
    return MsStack(
      gap: 8,
      children: [
        MsText('$title (${list.length})', strong: true),
        MsList(
          children: [
            for (final e in list) MsListRow(title: e.name, meta: [s.reason(e.reason.name)]),
          ],
        ),
      ],
    );
  }
}
