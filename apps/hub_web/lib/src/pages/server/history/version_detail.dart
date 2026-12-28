// A version of the history: who saved it, damaged files, differences with the
// one before, and what can be done with it.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/feedback.dart';
import '../../../widgets/lazy_rows.dart';

enum _Side { added, changed, removed }

class VersionDetail extends StatefulWidget {
  const VersionDetail({
    super.key,
    required this.space,
    required this.gen,
    required this.changes,
    required this.onRetry,
    required this.onNewer,
    required this.onOlder,
    required this.onRestore,
    required this.onDelete,
    required this.onRestoreFile,
  });

  final SpaceSummary space;
  final GenerationSummary gen;
  final Future<GenerationChanges> changes;
  final VoidCallback onRetry;

  /// Null at the ends of the history.
  final VoidCallback? onNewer;
  final VoidCallback? onOlder;
  final VoidCallback onRestore;
  final VoidCallback onDelete;
  final void Function(DamagedReport) onRestoreFile;

  @override
  State<VersionDetail> createState() => _VersionDetailState();
}

class _VersionDetailState extends State<VersionDetail> {
  /// Null until one is chosen: then the first with some files.
  _Side? _side;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final h = s.server.history;
    final f = s.fmt;
    final g = widget.gen;
    final n = f.gen(g.n);
    final head = g.n == widget.space.headN;
    final admin = app.isAdmin;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: h.detailLabel(n),
      child: MsPane(
        child: MsStack(
          gap: 20,
          children: [
            Row(
              spacing: PixelScope.of(context).d(8),
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: MsText(n, role: MsTextRole.display, fitWords: true),
                  ),
                ),
                MsButton.icon(
                  icon: MsIcons.arrowDown,
                  label: h.olderVersion,
                  onPressed: widget.onOlder,
                ),
                MsButton.icon(
                  icon: MsIcons.arrowUp,
                  label: h.newerVersion,
                  onPressed: widget.onNewer,
                ),
              ],
            ),
            Row(
              spacing: PixelScope.of(context).d(12),
              children: [
                MsAvatar(g.author, cell: 6, decorative: true),
                Expanded(
                  child: MsStack(
                    gap: 0,
                    children: [
                      MsText(s.versions.title(g), role: MsTextRole.titleS),
                      MsText(
                        '${g.author}, ${f.when(app.localTime(g.ts), app.now())}',
                        tone: MsTextTone.secondary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            MsStack(
              gap: 4,
              children: [
                MsText(h.content(f.size(g.stats.size), s.versions.files(g.stats.files), g.parent)),
                if (g.restoredPath != null && g.restoredFrom != null)
                  MsText(h.fileFrom(g.restoredPath!, g.restoredFrom!)),
              ],
            ),
            FutureBuilder<GenerationChanges>(
              future: widget.changes,
              builder: (context, snap) {
                if (snap.hasError) {
                  return MsAlert(
                    tone: MsTone.error,
                    title: s.versions.diffError,
                    text: errorText(s, snap.error!),
                    actions: [MsButton(label: s.actions.retry, onPressed: widget.onRetry)],
                  );
                }
                if (!snap.hasData) {
                  return MsLoading(label: s.actions.loading, child: const MsSkeleton(height: 240));
                }
                final d = snap.data!;
                return MsStack(
                  gap: 20,
                  children: [
                    if (d.damaged.isNotEmpty) _damaged(context, d.damaged, admin: admin),
                    _differences(context, d),
                  ],
                );
              },
            ),
            MsButtonScope(
              size: MsButtonSize.large,
              child: MsWrap(
                children: [
                  if (admin && !head)
                    MsButton(
                      label: h.restoreVersion(n),
                      icon: MsIcons.history,
                      variant: MsButtonVariant.primary,
                      onPressed: widget.onRestore,
                    ),
                  MsButton(
                    label: s.server.zip,
                    semanticLabel: h.zipOf(n),
                    icon: MsIcons.download,
                    onPressed: () => app.platform.download(
                      app.api.zipUrl(widget.space.id, n: g.n),
                      filename: '${widget.space.id}-${g.n}.zip',
                    ),
                  ),
                  if (admin && !head)
                    MsButton(
                      label: h.delete,
                      semanticLabel: h.deleteLabel(n),
                      icon: MsIcons.trash,
                      variant: MsButtonVariant.text,
                      onPressed: widget.onDelete,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _damaged(BuildContext context, List<DamagedReport> damaged, {required bool admin}) {
    final s = context.s;
    final h = s.server.history;
    final f = s.fmt;
    return MsAlert(
      tone: MsTone.stale,
      title: h.damagedTitle(damaged.length),
      text: h.damagedText,
      body: MsStack(
        gap: 12,
        children: [
          for (final r in damaged)
            MsSplitRow(
              start: MsStack(
                gap: 0,
                children: [
                  MsText(r.file.path, role: MsTextRole.mono),
                  MsText(
                    h.damagedState(
                      r.file.bad == null ? null : f.number(r.file.bad!),
                      r.file.total == null ? null : f.number(r.file.total!),
                      r.lastIntact == null ? null : f.gen(r.lastIntact!),
                    ),
                  ),
                ],
              ),
              end: admin
                  ? MsButton(
                      label: '${h.restoreFileConfirm}…',
                      semanticLabel: h.restoreFileLabel(r.file.path),
                      onPressed: r.lastIntact == null ? null : () => widget.onRestoreFile(r),
                    )
                  : MsText(h.needsAdmin),
            ),
        ],
      ),
    );
  }

  Widget _differences(BuildContext context, GenerationChanges d) {
    final s = context.s;
    final h = s.server.history;
    final f = s.fmt;
    DiffSection of(_Side k) => switch (k) {
      _Side.added => d.added,
      _Side.changed => d.changed,
      _Side.removed => d.removed,
    };
    final side =
        _side ??
        _Side.values.where((k) => k != _Side.added && of(k).total > 0).firstOrNull ??
        _Side.added;
    final files = of(side);
    return MsStack(
      gap: 4,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: PixelScope.of(context).d(4)),
          child: MsText(s.versions.diffWith(d.parent), role: MsTextRole.label),
        ),
        MsSegmented<_Side>(
          semanticLabel: s.versions.diffWith(d.parent),
          value: side,
          segments: [
            for (final k in _Side.values)
              MsSegment(
                value: k,
                count: f.number(of(k).total),
                label: switch (k) {
                  _Side.added => s.versions.added,
                  _Side.changed => s.versions.changed,
                  _Side.removed => s.versions.removed,
                },
              ),
          ],
          onChanged: (k) => setState(() => _side = k),
        ),
        MsSurface(
          color: MsTheme.colorsOf(context).surface,
          ink: MsTheme.colorsOf(context).onSurface,
          secondary: MsTheme.colorsOf(context).onSurfaceVariant,
          child: Padding(
            padding: EdgeInsets.all(PixelScope.of(context).d(16)),
            child: files.items.isEmpty
                ? MsText(h.noFiles, tone: MsTextTone.secondary)
                : LazyRows(
                    key: ValueKey(side),
                    count: files.items.length,
                    row: (context, i) {
                      final e = files.items[i];
                      return MsSplitRow(
                        runGap: 0,
                        minStart: 200,
                        start: MsText(e.path, role: MsTextRole.mono),
                        end: MsText(
                          e.prevSize == null
                              ? f.size(e.size)
                              : h.sizeChange(f.size(e.prevSize!), f.size(e.size)),
                          role: MsTextRole.bodyS,
                          tone: MsTextTone.secondary,
                        ),
                      );
                    },
                    builder: (context, rows, {required all}) => MsStack(gap: 8, children: rows),
                  ),
          ),
        ),
        if (files.truncated)
          MsText(
            h.shownOf(f.number(files.items.length), f.number(files.total)),
            role: MsTextRole.bodyS,
            tone: MsTextTone.secondary,
          ),
      ],
    );
  }
}
