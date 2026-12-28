// The chosen modpack, split between server and players.

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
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
        MsCard(
          kind: MsCardKind.static,
          child: Row(
            children: [
              PackIcon(url: h?.iconUrl, seed: h?.slug ?? imp.index.name, size: 64),
              const PixelGap(16, 0),
              Expanded(
                child: MsStack(
                  gap: 4,
                  children: [
                    MsText.label(s.chosenTitle, tone: MsTextTone.secondary),
                    MsText.h3(h?.title ?? imp.index.name, maxLines: 1),
                    MsMeta(base),
                  ],
                ),
              ),
              const PixelGap(16, 0),
              MsButton(
                label: s.change,
                icon: const MsIcon(MsIcons.refresh),
                onPressed: c.changePack,
              ),
            ],
          ),
        ),
        if (sp == null)
          MsFacts([MsFact(ns.mods, '${imp.pack.mods.length}')])
        else ...[
          MsAlert(
            title: s.splitTitle(sp.serverCount(ex), sp.clientCount(ex)),
            text: c.packClientOnly ? s.splitWhyClientOnly : s.splitWhy,
            icon: const MsIcon(MsIcons.mods),
            tone: MsAlertTone.info,
            actions: [
              MsButton(
                label: _open ? s.hideList : s.showList,
                size: MsButtonSize.sm,
                icon: MsIcon(_open ? MsIcons.chevDown : MsIcons.chev),
                onPressed: () => setState(() => _open = !_open),
              ),
            ],
          ),
          if (_open)
            Columns(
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
              tone: MsAlertTone.warn,
            ),
            MsList(
              children: [
                for (final e in sp.unknown)
                  MsListRow(
                    title: e.name,
                    meta: e.name == e.mod.file ? null : e.mod.file,
                    trail: MsCheckbox(
                      value: !ex.contains(e.key),
                      label: s.keepOnServer,
                      semanticLabel: '${s.keepOnServer}: ${e.name}',
                      onChanged: (on) => c.keepUnknownOnServer(e.key, on),
                    ),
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
        MsText('$title (${list.length})', weight: 700),
        MsList(
          children: [for (final e in list) MsListRow(title: e.name, meta: s.reason(e.reason.name))],
        ),
      ],
    );
  }
}
