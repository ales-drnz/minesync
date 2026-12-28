// A server's history: the versions with search and filters, and beside them the
// chosen one, with what changed in it and, for admins, the restore (which makes
// a new version: nothing is lost).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';
import '../common.dart';
import '../lazy_rows.dart';
import '../server/server_tabs.dart';
import '../shortcuts.dart';
import 'version_detail.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.space});

  /// Space id.
  final String space;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _query = TextEditingController();
  var _filter = VersionFilter.all;
  int? _selected;
  var _tab = DiffTab.changed;

  /// In a narrow window, the version is open over the list.
  var _open = false;

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
    final ss = AppStateScope.read(context).spaceState(widget.space);
    if (ss.history.isEmpty) unawaited(ss.loadHistory());
  }

  /// The list is read again when the hub has a version newer than the first one
  /// loaded (saves that arrived while the page was closed or open).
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
        final versions = context.s.versions;
        final list = [
          for (final g in ss.history)
            if (_filter.matches(g) && versions.matches(g, _query.text)) g,
        ];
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
              Widget detail({bool scroll = false}) => VersionDetail(
                key: ValueKey(sel!.n),
                space: sp,
                state: ss,
                version: sel,
                tab: _tab,
                onTab: (t) => setState(() => _tab = t),
                onNewer: newer,
                onOlder: older,
                scroll: scroll,
              );
              final tabs = ServerTabs(space: sp.id, current: ServerTab.history);
              final head = MsPageHead(
                title: context.s.server.tabHistory,
                text: [
                  sp.name,
                  ...worldFacts(context.s, sp, loaderVersion: true).take(2),
                ].join(', '),
              );
              final wide = box.maxWidth >= MediaQuery.textScalerOf(context).scale(g.d(720));
              if (!wide || ss.history.isEmpty) {
                return ScreenBody(
                  // the version opens from its top, the list is where it was
                  key: PageStorageKey(_open && sel != null && !wide),
                  children: [
                    tabs,
                    if (_open && sel != null) ...[
                      MsBackButton(
                        label: context.s.server.tabHistory,
                        onPressed: () => setState(() => _open = false),
                      ),
                      detail(),
                    ] else ...[
                      head,
                      _versions(context, ss, sp, list, sel, wide: wide),
                    ],
                  ],
                );
              }
              // the two columns have their own scroll, so that a version far
              // down the list opens in sight; the focus shape of what scrolls
              // needs 4 dp around it
              final edge = pagePadding(context);
              final four = g.d(4);
              Widget column(Widget child) => SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(four, four, four, edge),
                child: FocusTraversalGroup(child: child),
              );
              final width = math.min(box.maxWidth, g.d(MsWidths.page) + 2 * edge);
              return Align(
                alignment: AlignmentDirectional.topStart,
                child: SizedBox(
                  width: width,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(edge - four, edge - four, edge - four, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: EdgeInsets.all(four),
                          child: MsStack(gap: 24, children: [tabs, head]),
                        ),
                        SizedBox(height: g.d(16)),
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: g.d(8),
                            children: [
                              SizedBox(
                                width: math.max(g.d(352), width * .38),
                                child: column(_versions(context, ss, sp, list, sel, wide: true)),
                              ),
                              Expanded(
                                child: sel == null
                                    ? const SizedBox.shrink()
                                    : LayoutBuilder(
                                        builder: (context, box) => box.maxHeight < g.d(560)
                                            ? column(detail())
                                            : Padding(
                                                padding: EdgeInsets.fromLTRB(
                                                  four,
                                                  four,
                                                  four,
                                                  edge,
                                                ),
                                                child: detail(scroll: true),
                                              ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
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
    required bool wide,
  }) {
    final strings = context.s;
    final s = strings.history;
    if (ss.history.isEmpty) {
      if (ss.historyError != null) {
        return MsAlert(
          tone: MsTone.error,
          title: s.loadError,
          actions: [MsButton(label: strings.actions.retry, onPressed: ss.loadHistory)],
        );
      }
      return ss.historyLoading
          ? LoadingNote(s.loading)
          : MsEmptyState(icon: MsIcons.history, title: s.empty, text: s.emptyText);
    }
    return MsStack(
      gap: 12,
      children: [
        MsStack(
          gap: 8,
          children: [
            MsTextInput(
              controller: _query,
              icon: MsIcons.search,
              placeholder: strings.versions.searchHint,
              semanticLabel: strings.versions.searchLabel,
            ),
            MsSegmented<VersionFilter>(
              semanticLabel: s.filterLabel,
              value: _filter,
              segments: [
                for (final f in VersionFilter.values)
                  MsSegment(value: f, label: f.label(strings.versions)),
              ],
              onChanged: (f) => setState(() => _filter = f),
            ),
          ],
        ),
        if (list.isEmpty)
          MsText(s.noMatch, tone: MsTextTone.secondary)
        else
          LazyRows(
            count: list.length,
            row: (context, i) {
              final v = list[i];
              return VersionRow(
                v,
                current: v.n == sp.headN,
                selected: wide ? identical(v, sel) : null,
                onPressed: () => setState(() {
                  _selected = v.n;
                  _open = true;
                }),
              );
            },
            builder: (context, rows, {required all}) =>
                MsList(semanticLabel: strings.versions.listLabel(sp.name), children: rows),
          ),
        MsSplitRow(
          minStart: 96,
          start: MsText(strings.versions.count(sp.headN), tone: MsTextTone.secondary),
          end: ss.historyEnd
              ? const SizedBox.shrink()
              : MsButton(
                  label: strings.versions.older,
                  loading: ss.historyLoading,
                  onPressed: () => ss.loadHistory(more: true),
                ),
        ),
      ],
    );
  }
}
