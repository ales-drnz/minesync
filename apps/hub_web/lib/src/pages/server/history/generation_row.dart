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
      children: [
        MsWrap(
          children: [
            GenLevel(text: n, kind: g.kind),
            MsText(s.versions.title(g), role: MsTextRole.label),
            if (head) MsChip(s.versions.current, tone: MsChipTone.good),
            // the title says from which version; the chip adds which file
            if (g.restoredFrom != null && g.restoredPath != null)
              MsChip(h.fileRestoreOf(g.restoredPath!, f.gen(g.restoredFrom!))),
            if (damaged > 0)
              MsChip(
                h.damagedCount(damaged, regions),
                tone: MsChipTone.warning,
                icon: MsIcons.warn,
              ),
          ],
        ),
        MsText(
          [
            g.author,
            f.when(app.localTime(g.ts), app.now()),
            s.versions.files(g.stats.files),
            f.size(g.stats.size),
          ].join(', '),
          role: MsTextRole.bodyS,
          tone: MsTextTone.secondary,
        ),
        MsWrap(
          gap: 12,
          children: [
            ChangeCounts(stats: g.stats),
            SizedBox(
              width: PixelScope.of(context).d(120),
              child: MsProgress(
                value: fraction.clamp(0, 1).toDouble(),
                flat: true,
                semanticLabel: h.sizeBar,
              ),
            ),
          ],
        ),
      ],
    );
    final actions = MsButtonScope(
      size: MsButtonSize.small,
      dense: true,
      child: MsWrap(
        children: [
          MsButton(
            label: h.zip,
            icon: MsIcons.download,
            semanticLabel: h.zipOf(n),
            onPressed: () => app.platform.download(
              app.api.zipUrl(space.id, n: g.n),
              filename: '${space.id}-${g.n}.zip',
            ),
          ),
          if (app.isAdmin && !head) ...[
            MsButton(
              label: h.restore,
              icon: MsIcons.restore,
              semanticLabel: h.restoreLabel(n),
              onPressed: onRestore,
            ),
            MsButton.icon(icon: MsIcons.trash, label: h.deleteLabel(n), onPressed: onDelete),
          ],
          MsButton.icon(
            icon: open ? MsIcons.arrowUp : MsIcons.chevDown,
            label: open ? h.hideDiff(n) : h.showDiff(n),
            onPressed: onToggle,
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: h.rowLabel(n),
      child: MsRowBox(
        controls: true,
        child: MsStack(
          children: [
            MsSplitRow(start: main, end: actions, minStart: 360),
            if (open && diff != null) DiffView(gen: g, diff: diff!, onRestoreFile: onRestoreFile),
          ],
        ),
      ),
    );
  }
}
