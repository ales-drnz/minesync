// A version in the history: number, message or restore, author, size, actions.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/generation.dart';
import '../widgets/change_counts.dart';
import 'diff_view.dart';

class GenerationRow extends StatelessWidget {
  const GenerationRow({
    super.key,
    required this.space,
    required this.gen,
    required this.head,
    required this.fraction,
    required this.open,
    required this.diff,
    required this.onToggle,
    required this.onRestore,
    required this.onDelete,
    required this.onRestoreFile,
  });

  final SpaceSummary space;
  final GenerationSummary gen;
  final bool head;
  final double fraction;
  final bool open;
  final Future<GenerationChanges>? diff;
  final VoidCallback onToggle;
  final VoidCallback onRestore;
  final VoidCallback onDelete;
  final void Function(DamagedReport) onRestoreFile;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final h = s.server.history;
    final f = s.fmt;
    final g = gen;
    final n = f.gen(g.n);
    final damaged = g.damaged.length;
    final regions = g.damaged.every((d) => isRegion(d.path));
    final main = MsStack(
      gap: 4,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // compact pills and chips (24): the cards stay equally tall
        MsCompact(
          child: MsRow(
            gap: 8,
            children: [
              MsText(s.versions.title(g), weight: 700),
              // as in the app: «Current», not the technical term
              if (head) MsPill(s.versions.current, tone: MsStatusTone.ok),
              // the title says from which version; the chip adds which file
              if (g.restoredFrom != null && g.restoredPath != null)
                MsChip(h.fileRestoreOf(g.restoredPath!, f.gen(g.restoredFrom!))),
              if (damaged > 0) MsPill(h.damagedCount(damaged, regions), tone: MsStatusTone.warn),
            ],
          ),
        ),
        GenMeta(
          author: g.author,
          items: [
            f.when(app.localTime(g.ts), app.now()),
            s.versions.files(g.stats.files),
            f.size(g.stats.size),
          ],
        ),
      ],
    );
    final changes = SizedBox(
      width: PixelScope.of(context).d(120),
      child: MsStack(
        gap: 8,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChangeCounts(stats: g.stats),
          MsProgress(value: fraction.clamp(0, 1).toDouble(), thin: true, semanticLabel: h.sizeBar),
        ],
      ),
    );
    MsRow actionsRow({required bool wrap}) => MsRow(
      gap: 8,
      wrap: wrap,
      children: [
        MsButton(
          label: h.zip,
          size: MsButtonSize.sm,
          icon: const MsIcon(MsIcons.download),
          semanticLabel: h.zipOf(n),
          onPressed: () => app.platform.download(
            app.api.zipUrl(space.id, n: g.n),
            filename: '${space.id}-${g.n}.zip',
          ),
        ),
        if (app.isAdmin && !head)
          MsButton(
            label: h.restore,
            size: MsButtonSize.sm,
            icon: const MsIcon(MsIcons.history),
            semanticLabel: h.restoreLabel(n),
            onPressed: onRestore,
          ),
        if (app.isAdmin && !head)
          MsButton.icon(
            icon: const MsIcon(MsIcons.trash),
            size: MsButtonSize.sm,
            variant: MsButtonVariant.ghost,
            semanticLabel: h.deleteLabel(n),
            onPressed: onDelete,
          ),
        MsButton.icon(
          icon: const MsIcon(MsIcons.chevDown),
          size: MsButtonSize.sm,
          semanticLabel: open ? h.hideDiff(n) : h.showDiff(n),
          onPressed: onToggle,
        ),
      ],
    );
    return MsPanel(
      semanticLabel: h.rowLabel(n),
      child: MsStack(
        gap: 16,
        children: [
          LayoutBuilder(
            builder: (context, c) {
              final narrow = c.maxWidth < PixelScope.of(context).d(720);
              if (narrow) {
                return MsStack(
                  gap: 12,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MsLevel(n, tone: levelTone(g.kind)),
                    main,
                    changes,
                    actionsRow(wrap: true),
                  ],
                );
              }
              return Row(
                children: [
                  // fixed column of 56 (the number and the distance from the
                  // title)
                  GenLevel(text: n, kind: g.kind),
                  const PixelGap(16, 0),
                  Expanded(child: main),
                  const PixelGap(16, 0),
                  changes,
                  const PixelGap(16, 0),
                  // fixed width: the counts stay in a column
                  SizedBox(
                    width: PixelScope.of(context).d(app.isAdmin ? 340 : 150),
                    child: Align(alignment: Alignment.centerRight, child: actionsRow(wrap: false)),
                  ),
                ],
              );
            },
          ),
          if (open && diff != null) DiffView(gen: g, diff: diff!, onRestoreFile: onRestoreFile),
        ],
      ),
    );
  }
}
