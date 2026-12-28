// A server's history: list of versions with filter and search, detail of the
// chosen version with the differences from the one it starts from and, for
// admins, the restore (which creates a new version: nothing is lost).
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';
import '../common.dart';
import '../lazy_rows.dart';
import '../server/server_tabs.dart';
import '../shortcuts.dart';
import 'generation_detail.dart';
import 'generation_row.dart';

enum _Filter { all, saves, restores }

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.space});

  /// Space id.
  final String space;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _query = TextEditingController();
  var _filter = _Filter.all;
  int? _selected;
  var _tab = DiffTab.changed;

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
    final ss = AppStateScope.read(context).spaceState(widget.space);
    if (ss.history.isEmpty) unawaited(ss.loadHistory());
  }

  /// The list is reloaded when the hub has a version newer than the first one
  /// loaded (saves that arrived while the page was closed or open), as in the
  /// overview.
  void _maybeReload(SpaceSummary sp, SpaceState ss) {
    if (!ss.historyBehind(sp.head?.n)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ss.loadHistory());
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<GenerationSummary> _visible(SpaceState ss) {
    final versions = context.s.versions;
    return [
      for (final g in ss.history)
        if (switch (_filter) {
              _Filter.all => true,
              _Filter.saves => g.kind != GenerationKind.restore,
              _Filter.restores => g.kind == GenerationKind.restore,
            } &&
            versions.matches(g, _query.text))
          g,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final sp = app.space(widget.space);
    if (sp == null) return const SizedBox.shrink();
    final ss = app.spaceState(sp.id);
    _maybeReload(sp, ss);
    return ListenableBuilder(
      listenable: ss,
      builder: (context, _) {
        final list = _visible(ss);
        final sel = list.where((g) => g.n == _selected).firstOrNull ?? list.firstOrNull;
        final i = sel == null ? -1 : list.indexOf(sel);
        void pick(int j) => setState(() => _selected = list[j].n);
        final newer = i > 0 ? () => pick(i - 1) : null;
        final older = i >= 0 && i < list.length - 1 ? () => pick(i + 1) : null;
        return KeyShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowUp): newer,
            const SingleActivator(LogicalKeyboardKey.arrowDown): older,
          },
          child: LayoutBuilder(
            builder: (context, box) {
              final g = PixelScope.of(context);
              Widget detail({required bool scroll}) => sel == null
                  ? const SizedBox.shrink()
                  : GenerationDetail(
                      key: ValueKey(sel.n),
                      space: sp,
                      state: ss,
                      gen: sel,
                      tab: _tab,
                      onTab: (t) => setState(() => _tab = t),
                      onNewer: newer,
                      onOlder: older,
                      scroll: scroll,
                    );
              // narrow window: a single column that scrolls as a whole
              if (box.maxWidth < g.d(820)) {
                return ScreenBody(
                  children: [
                    ServerTabs(space: sp.id, current: ServerTab.history),
                    GenerationTitle(space: sp),
                    _versions(context, ss, sp, list, sel, scroll: false),
                    detail(scroll: false),
                  ],
                );
              }
              // the two columns take the whole window height and scroll
              // inside: they open already at their own size
              return Padding(
                padding: EdgeInsets.fromLTRB(g.d(24), g.d(24), g.d(24), g.d(24)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ServerTabs(space: sp.id, current: ServerTab.history),
                    SizedBox(height: g.d(16)),
                    GenerationTitle(space: sp),
                    SizedBox(height: g.d(16)),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _versions(context, ss, sp, list, sel, scroll: true)),
                          SizedBox(width: g.d(16)),
                          Expanded(child: detail(scroll: true)),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _versions(
    BuildContext context,
    SpaceState ss,
    SpaceSummary sp,
    List<GenerationSummary> list,
    GenerationSummary? sel, {
    required bool scroll,
  }) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.history;
    final now = app.now();
    final rows = LazyRows(
      count: list.length,
      row: (context, i) {
        final g = list[i];
        return GenerationRow(
          gen: g,
          isHead: g.n == sp.headN,
          selected: identical(g, sel),
          when: strings.fmt.when(app.localTime(g.ts), now),
          onTap: () => setState(() => _selected = g.n),
        );
      },
      builder: (context, rows, {required all}) =>
          MsList(fill: scroll, semanticLabel: strings.versions.listLabel(sp.name), children: rows),
    );
    return MsPanel(
      fillBody: scroll,
      title: s.versions,
      actions: [MsText.small(strings.versions.count(sp.headN), tone: MsTextTone.secondary)],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PixelScope.of(context).d(12),
        children: [
          // search and filter of equal height; in a narrow column the search
          // goes below instead of shrinking to a few letters
          LayoutBuilder(
            builder: (context, box) {
              final g = PixelScope.of(context);
              // as wide as the column only when alone on a row; next to the
              // search it takes its own width (in a Row it has no limit)
              MsSegmented<_Filter> filter({required bool expand}) => MsSegmented<_Filter>(
                expand: expand,
                semanticLabel: s.filterLabel,
                value: _filter,
                segments: [
                  MsSegment(value: _Filter.all, label: strings.versions.filterAll),
                  MsSegment(value: _Filter.saves, label: strings.versions.filterSaves),
                  MsSegment(value: _Filter.restores, label: strings.versions.filterRestores),
                ],
                onChanged: (f) => setState(() => _filter = f),
              );
              final search = MsTextInput(
                controller: _query,
                dense: true,
                placeholder: strings.versions.searchHint,
                semanticLabel: strings.versions.searchLabel,
              );
              if (box.maxWidth < g.d(560)) {
                return MsStack(
                  gap: 8,
                  children: [
                    search,
                    Align(alignment: Alignment.centerLeft, child: filter(expand: true)),
                  ],
                );
              }
              return Row(
                spacing: g.d(8),
                children: [
                  filter(expand: false),
                  Expanded(child: search),
                ],
              );
            },
          ),
          if (ss.historyError != null && ss.history.isEmpty)
            MsAlert(
              tone: MsAlertTone.err,
              title: s.loadError,
              actions: [
                MsButton(
                  label: strings.actions.retry,
                  size: MsButtonSize.sm,
                  onPressed: ss.loadHistory,
                ),
              ],
            )
          else if (list.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: PixelScope.of(context).d(8)),
              child: ss.historyLoading
                  ? MsText.small(s.loading, tone: MsTextTone.secondary)
                  : MsText.small(
                      ss.history.isEmpty ? s.empty : s.noMatch,
                      tone: MsTextTone.secondary,
                    ),
            )
          else if (scroll)
            // down to the bottom of the panel, with the rows scrolling inside
            Expanded(child: rows)
          else
            rows,
          // the actions sit on the right, as in the panel footers
          if (!ss.historyEnd && ss.history.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: MsButton(
                label: s.showOlder,
                variant: MsButtonVariant.ghost,
                size: MsButtonSize.sm,
                loading: ss.historyLoading,
                onPressed: () => ss.loadHistory(more: true),
              ),
            ),
        ],
      ),
    );
  }
}
