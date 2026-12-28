// History tab: generations from newest (#N, message or restore, HEAD, damaged
// files, author · date · files · size, +~−, size bar), search and filters,
// previous pages. Actions: zip for everyone; restore and delete for admins;
// differences with the previous one (at most 120 files per group) with damaged
// files and «Restore intact».
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../router.dart';
import '../../../shell/feedback.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/lazy_rows.dart';
import '../server_data.dart';
import '../widgets/load_state.dart';
import 'generation_row.dart';
import 'history_dialogs.dart';

/// Generations requested per page.
const historyPageSize = 20;

enum HistoryFilter { all, saves, restores, damaged }

class HistoryTab extends StatefulWidget {
  const HistoryTab({super.key, required this.space});
  final SpaceSummary space;

  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  final _gens = <GenerationSummary>[];
  Object? _error;
  bool _loading = true;
  bool _more = false;
  bool _loadingMore = false;
  final _open = <int>{};
  final _diffs = <int, Future<GenerationChanges>>{};
  final _query = TextEditingController();
  var _filter = HistoryFilter.all;

  SpaceSummary get sp => widget.space;

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
    _reload();
  }

  @override
  void didUpdateWidget(HistoryTab old) {
    super.didUpdateWidget(old);
    if (old.space.headDigest != sp.headDigest) _reload();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final api = HubStateScope.read(context).api;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await api.generations(sp.id, limit: historyPageSize);
      if (!mounted) return;
      setState(() {
        _gens
          ..clear()
          ..addAll(page);
        _more = page.length >= historyPageSize;
        _diffs.clear();
        _loading = false;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_gens.isEmpty) return;
    final api = HubStateScope.read(context).api;
    setState(() => _loadingMore = true);
    try {
      final page = await api.generations(sp.id, before: _gens.last.n, limit: historyPageSize);
      if (!mounted) return;
      setState(() {
        _gens.addAll(page);
        _more = page.length >= historyPageSize;
      });
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _toggle(int n) => setState(() {
    if (!_open.remove(n)) {
      _open.add(n);
      _diffs[n] ??= HubStateScope.read(context).api.diff(sp.id, n, limit: diffDefaultLimit);
    }
  });

  /// After an action: rereads the history, the server and the shared data.
  Future<void> _afterChange() async {
    final app = HubStateScope.read(context);
    final data = ServerData.of(app, sp.id);
    await Future.wait([_reload(), app.refreshSpaces(), data.reloadDetails()]);
  }

  Future<void> _restore(GenerationSummary g) async {
    final app = HubStateScope.read(context);
    final s = context.s;
    final ok = await showMsDialog<bool>(
      context: context,
      builder: (c) => RestoreDialog(space: sp, gen: g, next: sp.headN + 1),
    );
    if (ok != true || !mounted) return;
    try {
      final r = await app.api.restore(sp.id, g.n);
      if (!mounted) return;
      toast(context, s.versions.restored(g.n, r.n));
      await _afterChange();
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    }
  }

  Future<void> _delete(GenerationSummary g) async {
    final app = HubStateScope.read(context);
    final s = context.s;
    final h = s.server.history;
    final ok = await showMsDialog<bool>(
      context: context,
      builder: (c) => DeleteDialog(space: sp, gen: g),
    );
    if (ok != true || !mounted) return;
    try {
      final r = await app.api.deleteGeneration(sp.id, g.n);
      if (!mounted) return;
      toast(context, h.deleted(s.fmt.gen(g.n)), text: h.freedText(s.fmt.size(r.bytes)));
      setState(() {
        _gens.removeWhere((x) => x.n == g.n);
        _open.remove(g.n);
      });
      await _afterChange();
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    }
  }

  Future<void> _restoreFile(GenerationSummary g, DamagedReport d) async {
    final app = HubStateScope.read(context);
    final s = context.s;
    final h = s.server.history;
    final ok = await showMsDialog<bool>(
      context: context,
      builder: (c) => RestoreFileDialog(space: sp, report: d),
    );
    if (ok != true || !mounted) return;
    try {
      final r = await app.api.restoreFile(
        sp.id,
        RestoreFileRequest(path: d.file.path, from: d.lastIntact ?? 0),
      );
      if (!mounted) return;
      toast(context, h.fileRestored(d.file.path), text: h.newGen(s.fmt.gen(r.n)));
      await _afterChange();
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    }
  }

  bool _keep(GenerationSummary g, String q) {
    final ok = switch (_filter) {
      HistoryFilter.all => true,
      HistoryFilter.saves => g.kind != GenerationKind.restore,
      HistoryFilter.restores => g.kind == GenerationKind.restore,
      HistoryFilter.damaged => g.damaged.isNotEmpty,
    };
    return ok && context.s.versions.matches(g, q);
  }

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final h = s.server.history;
    final f = s.fmt;
    final det = ServerDataScope.of(context).details.value;
    if (_loading && _gens.isEmpty) return LoadState(error: null, onRetry: _reload);
    if (_error != null && _gens.isEmpty) return LoadState(error: _error, onRetry: _reload);
    if (_gens.isEmpty) {
      return MsPanel(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: PixelScope.of(context).d(24)),
          child: MsEmptyState(
            title: h.emptyTitle,
            text: h.emptyText,
            art: const MsIcon(MsIcons.history, size: 32),
          ),
        ),
      );
    }
    final usage = det?.usage;
    final total = usage?.generations ?? _gens.length;
    final q = _query.text.trim().toLowerCase();
    final shown = _gens.where((g) => _keep(g, q)).toList();
    final biggest = _gens.map((g) => g.stats.size).fold(1, (a, b) => a > b ? a : b);
    final rules = det?.settings?.history;
    final remaining = usage == null ? null : (usage.generations - _gens.length).clamp(0, 1 << 30);
    return MsStack(
      gap: 16,
      children: [
        MsStack(
          gap: 16,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MsStack(
              gap: 4,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MsText.h2(s.versions.count(total)),
                if (usage != null)
                  MsText(
                    h.lead(f.size(usage.logical), f.size(usage.referenced)),
                    tone: MsTextTone.secondary,
                  ),
              ],
            ),
            MsRow(
              gap: 12,
              children: [
                SizedBox(
                  width: PixelScope.of(context).d(260),
                  child: MsTextInput(
                    controller: _query,
                    placeholder: s.versions.searchHint,
                    semanticLabel: s.versions.searchLabel,
                  ),
                ),
                MsScrollX(
                  child: MsSegmented<HistoryFilter>(
                    semanticLabel: h.filterLabel,
                    value: _filter,
                    segments: [
                      for (final k in HistoryFilter.values)
                        MsSegment(
                          value: k,
                          label: switch (k) {
                            HistoryFilter.all => s.versions.filterAll,
                            HistoryFilter.saves => s.versions.filterSaves,
                            HistoryFilter.restores => s.versions.filterRestores,
                            HistoryFilter.damaged => h.filterDamaged,
                          },
                        ),
                    ],
                    onChanged: (k) => setState(() => _filter = k),
                  ),
                ),
              ],
            ),
          ],
        ),
        if (rules != null)
          MsSlot(
            padding: const EdgeInsets.all(16),
            // compact button: the row is as tall as the text
            child: MsCompact(
              child: MsRow(
                gap: 12,
                children: [
                  MsText.small(h.retention(rules)),
                  if (app.isAdmin)
                    MsButton(
                      label: h.changeRules,
                      size: MsButtonSize.sm,
                      variant: MsButtonVariant.ghost,
                      onPressed: () => context.go(HubRoutes.server(sp.id, ServerTab.admin)),
                    ),
                ],
              ),
            ),
          ),
        if (shown.isEmpty)
          MsText(s.server.noMatch, tone: MsTextTone.secondary)
        else
          Semantics(
            label: s.versions.listLabel(sp.name),
            container: true,
            child: LazyRows(
              count: shown.length,
              row: (context, i) {
                final g = shown[i];
                return GenerationRow(
                  key: ValueKey(g.n),
                  space: sp,
                  gen: g,
                  head: g.n == sp.headN,
                  fraction: g.stats.size / biggest,
                  open: _open.contains(g.n),
                  diff: _diffs[g.n],
                  onToggle: () => _toggle(g.n),
                  onRestore: () => _restore(g),
                  onDelete: () => _delete(g),
                  onRestoreFile: (d) => _restoreFile(g, d),
                );
              },
              builder: (context, rows, {required all}) => MsStack(gap: 12, children: rows),
            ),
          ),
        if (_more)
          Align(
            alignment: Alignment.centerLeft,
            child: MsButton(
              label: h.loadMore(remaining),
              variant: MsButtonVariant.ghost,
              loading: _loadingMore,
              onPressed: _loadingMore ? null : _loadMore,
            ),
          ),
      ],
    );
  }
}
