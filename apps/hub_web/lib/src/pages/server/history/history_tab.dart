// History tab: the versions from the newest, with search, filters and the
// previous pages; beside them the one chosen, with zip for everyone, restore and
// delete for admins.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show RestoreDialog, VersionFilter, VersionRow;

import '../../../l10n/l10n.dart';
import '../../../router.dart';
import '../../../widgets/feedback.dart';
import '../../../state/hub_state.dart';
import '../../../state/retry_when_online.dart';
import '../../../widgets/lazy_rows.dart';
import '../server_data.dart';
import '../widgets/list_detail.dart';
import '../widgets/load_state.dart';
import '../widgets/tab_head.dart';
import 'history_dialogs.dart';
import 'version_detail.dart';

/// Generations requested per page.
const historyPageSize = 20;

class HistoryTab extends StatefulWidget {
  const HistoryTab({super.key, required this.space, this.open});
  final SpaceSummary space;

  /// The version in the address; without one, beside the list there is the
  /// first.
  final int? open;

  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> with RetryWhenOnline, DetailInAddress {
  final _gens = <GenerationSummary>[];
  Object? _error;
  bool _loading = true;
  bool _more = false;
  bool _loadingMore = false;

  /// The last reading asked for: an older one no longer counts.
  int _reading = 0;
  final _diffs = <int, Future<GenerationChanges>>{};
  final _query = TextEditingController();
  var _filter = VersionFilter.all;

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
    final open = widget.open;
    if (old.space.headDigest != sp.headDigest ||
        // further back than what was read
        open != old.open && open != null && _more && open < _gens.last.n) {
      _reload();
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  void retryFailed() {
    _diffs.clear();
    if (_error != null) _reload();
  }

  GenerationSummary? get _opened => _gens.where((g) => g.n == widget.open).firstOrNull;

  /// Opens the version [n], in the place of the one open if [over].
  void _show(int n, {bool over = true}) => openDetail(HubRoutes.version(sp.id, n), over: over);

  void _close() => closeDetail(HubRoutes.server(sp.id, ServerTab.history));

  /// Reads the history again: as far back as it was, and as the version open.
  Future<void> _reload() async {
    final reading = ++_reading;
    final to = [?_gens.lastOrNull?.n, ?widget.open].fold<int?>(null, (a, n) => math.min(a ?? n, n));
    final api = HubStateScope.read(context).api;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final all = [...await api.generations(sp.id, limit: historyPageSize)];
      var more = all.length >= historyPageSize;
      while (more && to != null && all.last.n > to) {
        // 500 at most: the limit of the hub
        final limit = math.min(all.last.n - to, 500);
        final page = await api.generations(sp.id, before: all.last.n, limit: limit);
        final wanted = page.where((g) => g.n >= to);
        all.addAll(wanted);
        // the numbers have gaps: the page can go further back
        if (wanted.length < page.length) break;
        more = page.length >= limit;
      }
      if (!mounted || reading != _reading) return;
      setState(() {
        _gens
          ..clear()
          ..addAll(all);
        _more = more;
        _diffs.clear();
        _loading = false;
      });
    } on Object catch (e) {
      if (mounted && reading == _reading) {
        failed = true;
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
    final reading = _reading;
    setState(() => _loadingMore = true);
    try {
      final page = await api.generations(sp.id, before: _gens.last.n, limit: historyPageSize);
      if (!mounted || reading != _reading) return;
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

  Future<GenerationChanges> _changes(int n) => _diffs[n] ??= watched(
    HubStateScope.read(context).api.diff(sp.id, n, limit: diffDefaultLimit),
  );

  /// The version before the oldest one read.
  Future<void> _olderPage() async {
    final last = _gens.length;
    await _loadMore();
    if (mounted && _gens.length > last) _show(_gens[last].n);
  }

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
      builder: (c) => RestoreDialog(
        // from the live state: it follows the lock while it is open
        space: HubStateScope.of(c).space(sp.id) ?? sp,
        version: g,
        onConfirm: () => Navigator.of(c).pop(true),
        onCancel: () => Navigator.of(c).pop(false),
      ),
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
      toast(context, h.deleted(s.fmt.gen(g.n)), detail: h.freedText(s.fmt.size(r.bytes)));
      setState(() => _gens.removeWhere((x) => x.n == g.n));
      if (widget.open != null) _close();
      await _afterChange();
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    }
  }

  Future<void> _restoreFile(DamagedReport d) async {
    final app = HubStateScope.read(context);
    final s = context.s;
    final h = s.server.history;
    final ok = await showMsDialog<bool>(
      context: context,
      builder: (c) => RestoreFileDialog(space: HubStateScope.of(c).space(sp.id) ?? sp, report: d),
    );
    if (ok != true || !mounted) return;
    try {
      final r = await app.api.restoreFile(
        sp.id,
        RestoreFileRequest(path: d.file.path, from: d.lastIntact ?? 0),
      );
      if (!mounted) return;
      toast(context, h.fileRestored(d.file.path), detail: h.newGen(s.fmt.gen(r.n)));
      await _afterChange();
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final h = s.server.history;
    final f = s.fmt;
    final usage = ServerDataScope.of(context).details.value?.usage;
    final versions = s.versions.count(usage?.generations ?? _gens.length);
    return MsStack(
      gap: 24,
      children: [
        TabHead(
          space: sp,
          title: s.server.tabHistory,
          more: usage == null || _gens.isEmpty
              ? null
              : h.lead(
                  usage.oldest == null
                      ? versions
                      : h.range(versions, f.gen(usage.oldest!), f.gen(sp.headN)),
                  f.size(usage.logical),
                  f.size(usage.referenced),
                ),
        ),
        if (_gens.isNotEmpty) ...[
          _list(context, usage?.generations),
          _Retention(space: sp),
        ] else if (_loading || _error != null)
          LoadState(error: _error, onRetry: _reload)
        else
          MsEmptyState(icon: MsIcons.history, title: h.emptyTitle, text: h.emptyText),
      ],
    );
  }

  Widget _list(BuildContext context, int? total) {
    final s = context.s;
    final h = s.server.history;
    final shown = _gens
        .where((g) => _filter.matches(g) && s.versions.matches(g, _query.text))
        .toList();
    final phone = MsTheme.phoneOf(context);
    final opened = _opened;
    final sel = opened ?? shown.firstOrNull;
    final at = sel == null ? -1 : _gens.indexOf(sel);
    void choose(int i) => _show(_gens[i].n);
    return ListDetail(
      back: s.server.tabHistory,
      open: opened != null,
      onBack: _close,
      list: MsStack(
        gap: 12,
        children: [
          MsStack(
            gap: 8,
            children: [
              MsTextInput(
                controller: _query,
                icon: MsIcons.search,
                placeholder: s.versions.searchHint,
                semanticLabel: s.versions.searchLabel,
              ),
              MsSegmented<VersionFilter>(
                semanticLabel: h.filterLabel,
                value: _filter,
                segments: [
                  for (final k in VersionFilter.values)
                    MsSegment(value: k, label: k.label(s.versions)),
                ],
                onChanged: (k) => setState(() => _filter = k),
              ),
            ],
          ),
          if (shown.isEmpty)
            MsText(s.server.noMatch, tone: MsTextTone.secondary)
          else
            LazyRows(
              count: shown.length,
              row: (context, i) {
                final g = shown[i];
                return VersionRow(
                  g,
                  key: ValueKey(g.n),
                  current: g.n == sp.headN,
                  selected: phone ? null : g.n == sel?.n,
                  onPressed: () => _show(g.n, over: opened != null),
                );
              },
              builder: (context, rows, {required all}) =>
                  MsList(semanticLabel: s.versions.listLabel(sp.name), children: rows),
            ),
          if (_more)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: MsButton(
                label: h.older(total == null ? null : total - _gens.length),
                loading: _loadingMore,
                onPressed: _loadingMore ? null : _loadMore,
              ),
            ),
        ],
      ),
      // on a phone it is read only when it is opened
      detail: sel == null || (phone && opened == null)
          ? null
          : VersionDetail(
              key: ValueKey(sel.n),
              space: sp,
              gen: sel,
              changes: _changes(sel.n),
              onRetry: () => setState(() => _diffs.remove(sel.n)),
              onNewer: at > 0 ? () => choose(at - 1) : null,
              onOlder: at < _gens.length - 1
                  ? () => choose(at + 1)
                  : _more && !_loadingMore
                  ? _olderPage
                  : null,
              onRestore: () => _restore(sel),
              onDelete: () => _delete(sel),
              onRestoreFile: _restoreFile,
            ),
    );
  }
}

/// How long the versions are kept, and by whose rules.
class _Retention extends StatelessWidget {
  const _Retention({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final det = ServerDataScope.of(context).details.value;
    final rules = det?.settings?.history;
    if (det == null || rules == null) return const SizedBox.shrink();
    final app = HubStateScope.of(context);
    final h = context.s.server.history;
    final own = (det.overrides['history'] as Map<String, Object?>?)?.isNotEmpty ?? false;
    final global = det.inherited?.history ?? const HistorySettings();
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(
          h.retentionTitle,
          trailing: app.isAdmin
              ? MsButton(
                  label: h.changeRules,
                  icon: MsIcons.gear,
                  onPressed: () => context.go(HubRoutes.server(space.id, ServerTab.admin)),
                )
              : null,
        ),
        MsText(h.retention(rules)),
        MsText(
          [
            own ? h.ownRules(space.name, global) : h.hubRules,
            if (!app.isAdmin) h.adminChanges,
          ].join(' '),
          tone: MsTextTone.secondary,
        ),
      ],
    );
  }
}
