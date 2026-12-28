// Differences of a version with the previous one, with the damaged files.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shell/feedback.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/lazy_rows.dart';

bool isRegion(String p) => p.endsWith('.mca') || p.endsWith('.mcr');

class DiffView extends StatelessWidget {
  const DiffView({required this.gen, required this.diff, required this.onRestoreFile});

  final GenerationSummary gen;
  final Future<GenerationChanges> diff;
  final void Function(DamagedReport) onRestoreFile;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final h = s.server.history;
    final f = s.fmt;
    return FutureBuilder<GenerationChanges>(
      future: diff,
      builder: (context, snap) {
        if (snap.hasError) {
          return MsAlert(
            tone: MsAlertTone.err,
            title: s.versions.diffError,
            text: errorText(s, snap.error!),
          );
        }
        if (!snap.hasData) return const MsSkeleton.text();
        final d = snap.data!;
        Widget section(String title, MsTextTone tone, String sign, DiffSection sec, String none) {
          return MsStack(
            gap: 8,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MsText.rich(
                [MsSpan('$title '), MsSpan(s.fmt.number(sec.total), strong: true)],
                kind: MsTextKind.label,
                tone: tone,
              ),
              MsSlot(
                child: sec.items.isEmpty
                    ? MsText.small(none, tone: MsTextTone.secondary)
                    : LazyRows(
                        count: sec.items.length,
                        row: (context, i) {
                          final e = sec.items[i];
                          return Row(
                            children: [
                              MsText.mono(sign, tone: tone),
                              const PixelGap(8, 0),
                              Expanded(child: MsText.mono(e.path)),
                              const PixelGap(8, 0),
                              MsText.mono(
                                e.prevSize == null
                                    ? f.size(e.size)
                                    : '${f.size(e.prevSize!)} → ${f.size(e.size)}',
                                tone: MsTextTone.secondary,
                              ),
                            ],
                          );
                        },
                        builder: (context, rows, {required all}) => MsStack(gap: 4, children: rows),
                      ),
              ),
              MsText.small(
                sec.truncated
                    ? h.shownOf(s.fmt.number(sec.items.length), s.fmt.number(sec.total))
                    : h.allShown,
                tone: MsTextTone.secondary,
              ),
            ],
          );
        }

        return MsStack(
          gap: 16,
          children: [
            const MsDivider(),
            MsRow(
              gap: 12,
              children: [
                MsText.label(s.versions.diffWith(d.parent), tone: MsTextTone.secondary),
                MsText.small(h.diffLimit(diffDefaultLimit), tone: MsTextTone.secondary),
              ],
            ),
            LayoutBuilder(
              builder: (context, c) {
                final cols = [
                  section(s.versions.added, MsTextTone.ok, '+', d.added, h.noneAdded),
                  section(s.versions.changed, MsTextTone.warn, '~', d.changed, h.noneChanged),
                  section(s.versions.removed, MsTextTone.err, '−', d.removed, h.noneRemoved),
                ];
                final g = PixelScope.of(context);
                if (c.maxWidth < g.d(3 * 260 + 2 * 16)) return MsStack(gap: 16, children: cols);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: g.d(16),
                  children: [for (final x in cols) Expanded(child: x)],
                );
              },
            ),
            if (d.damaged.isNotEmpty)
              MsStack(
                gap: 12,
                children: [
                  MsAlert(
                    tone: MsAlertTone.warn,
                    title: h.damagedTitle(d.damaged.length),
                    text: h.damagedText,
                  ),
                  MsScrollX(
                    child: MsTable(
                      semanticLabel: h.damagedTitle(d.damaged.length),
                      columns: [
                        MsTableColumn(h.colFile),
                        MsTableColumn(h.colChunks),
                        MsTableColumn(h.colIntact),
                        MsTableColumn(h.colAction, end: true),
                      ],
                      rows: [
                        for (final r in d.damaged)
                          [
                            MsText.mono(r.file.path),
                            MsText.small(
                              r.file.bad == null
                                  ? '—'
                                  : r.file.total == null
                                  ? s.fmt.number(r.file.bad!)
                                  : h.chunksOf(
                                      s.fmt.number(r.file.bad!),
                                      s.fmt.number(r.file.total!),
                                    ),
                            ),
                            r.lastIntact == null
                                ? MsText.small(h.noIntact, tone: MsTextTone.secondary)
                                : MsLevel(f.gen(r.lastIntact!)),
                            if (!app.isAdmin)
                              MsText.small(h.needsAdmin, tone: MsTextTone.secondary)
                            else
                              MsButton(
                                label: h.restoreIntact,
                                size: MsButtonSize.sm,
                                semanticLabel: r.lastIntact == null
                                    ? h.restoreIntact
                                    : h.restoreIntactLabel(r.file.path, f.gen(r.lastIntact!)),
                                onPressed: r.lastIntact == null ? null : () => onRestoreFile(r),
                              ),
                          ],
                      ],
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}
