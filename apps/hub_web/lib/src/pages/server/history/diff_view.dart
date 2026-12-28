// Differences of a version with the previous one, with the damaged files.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../widgets/feedback.dart';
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
            tone: MsTone.error,
            title: s.versions.diffError,
            text: errorText(s, snap.error!),
          );
        }
        if (!snap.hasData) {
          return MsLoading(label: s.actions.loading, child: const MsSkeleton());
        }
        final d = snap.data!;
        Widget section(String title, MsTextTone tone, String sign, DiffSection sec, String none) {
          return MsStack(
            gap: 8,
            children: [
              MsText('$title ${s.fmt.number(sec.total)}', role: MsTextRole.label, tone: tone),
              if (sec.items.isEmpty)
                MsText(none, role: MsTextRole.bodyS, tone: MsTextTone.secondary)
              else
                LazyRows(
                  count: sec.items.length,
                  row: (context, i) {
                    final e = sec.items[i];
                    return MsStack(
                      gap: 0,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: PixelScope.of(context).d(8),
                          children: [
                            MsText(sign, role: MsTextRole.mono, tone: tone),
                            Expanded(child: MsText(e.path, role: MsTextRole.mono)),
                          ],
                        ),
                        MsText(
                          e.prevSize == null
                              ? f.size(e.size)
                              : h.sizeChange(f.size(e.prevSize!), f.size(e.size)),
                          role: MsTextRole.bodyS,
                          tone: MsTextTone.secondary,
                        ),
                      ],
                    );
                  },
                  builder: (context, rows, {required all}) => MsStack(gap: 4, children: rows),
                ),
              MsText(
                sec.truncated
                    ? h.shownOf(s.fmt.number(sec.items.length), s.fmt.number(sec.total))
                    : h.allShown,
                role: MsTextRole.bodyS,
                tone: MsTextTone.secondary,
              ),
            ],
          );
        }

        return MsStack(
          children: [
            MsStack(
              gap: 0,
              children: [
                MsText(s.versions.diffWith(d.parent), role: MsTextRole.label),
                MsText(
                  h.diffLimit(diffDefaultLimit),
                  role: MsTextRole.bodyS,
                  tone: MsTextTone.secondary,
                ),
              ],
            ),
            MsColumns(
              minWidth: 260,
              gap: 16,
              children: [
                (1, section(s.versions.added, MsTextTone.free, '+', d.added, h.noneAdded)),
                (1, section(s.versions.changed, MsTextTone.stale, '~', d.changed, h.noneChanged)),
                (1, section(s.versions.removed, MsTextTone.error, '−', d.removed, h.noneRemoved)),
              ],
            ),
            if (d.damaged.isNotEmpty)
              MsStack(
                gap: 12,
                children: [
                  MsAlert(
                    tone: MsTone.stale,
                    title: h.damagedTitle(d.damaged.length),
                    text: h.damagedText,
                  ),
                  MsTable(
                    semanticLabel: h.damagedTitle(d.damaged.length),
                    minWidth: 720,
                    columns: [
                      MsTableColumn(h.colFile, flex: 2),
                      MsTableColumn(h.colChunks, end: false),
                      MsTableColumn(h.colIntact, end: false),
                      MsTableColumn(h.colAction),
                    ],
                    rows: [
                      for (final r in d.damaged)
                        [
                          MsText(r.file.path, role: MsTextRole.mono),
                          MsText(
                            r.file.bad == null
                                ? '—'
                                : r.file.total == null
                                ? s.fmt.number(r.file.bad!)
                                : h.chunksOf(
                                    s.fmt.number(r.file.bad!),
                                    s.fmt.number(r.file.total!),
                                  ),
                          ),
                          MsText(r.lastIntact == null ? h.noIntact : f.gen(r.lastIntact!)),
                          if (!app.isAdmin)
                            MsText(h.needsAdmin, tone: MsTextTone.secondary)
                          else
                            MsButton(
                              label: h.restoreIntact,
                              semanticLabel: r.lastIntact == null
                                  ? h.restoreIntact
                                  : h.restoreIntactLabel(r.file.path, f.gen(r.lastIntact!)),
                              onPressed: r.lastIntact == null ? null : () => onRestoreFile(r),
                            ),
                        ],
                    ],
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}
