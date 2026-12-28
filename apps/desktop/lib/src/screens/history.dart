// A server's history: list of versions with filter and search, detail of the
// chosen version with the differences from the one it starts from and, for
// admins, the restore (which creates a new version: nothing is lost).
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';
import '../state/space_state.dart';
import 'common.dart';
import 'server.dart' show GenerationRow;

/// Files shown per tab in the detail.
const _filesShown = 12;

/// Files shown when the list scrolls inside the column.
const _filesShownScroll = 300;

enum _Filter { all, saves, restores }

enum _DiffTab { added, changed, removed }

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
  var _tab = _DiffTab.changed;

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
                  : _Detail(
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
                    _Title(space: sp),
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
                    _Title(space: sp),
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
    final rows = [
      for (final g in list)
        GenerationRow(
          gen: g,
          isHead: g.n == sp.headN,
          selected: identical(g, sel),
          when: strings.fmt.when(app.localTime(g.ts), now),
          onTap: () => setState(() => _selected = g.n),
        ),
    ];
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
            Expanded(
              child: MsList(
                fill: true,
                semanticLabel: strings.versions.listLabel(sp.name),
                children: rows,
              ),
            )
          else
            MsList(semanticLabel: strings.versions.listLabel(sp.name), children: rows),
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

class _Title extends StatelessWidget {
  const _Title({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final s = context.s.history;
    // the explanation is always below the title, as in the other sections
    return MsStack(
      gap: 4,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MsText.h2(s.title(space.name)),
        MsText(s.intro, tone: MsTextTone.secondary),
      ],
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({
    super.key,
    required this.space,
    required this.state,
    required this.gen,
    required this.tab,
    required this.onTab,
    required this.onNewer,
    required this.onOlder,
    this.scroll = false,
  });

  /// As tall as the column, with the content scrolling inside.
  final bool scroll;

  final SpaceSummary space;
  final SpaceState state;
  final GenerationSummary gen;
  final _DiffTab tab;
  final ValueChanged<_DiffTab> onTab;
  final VoidCallback? onNewer;
  final VoidCallback? onOlder;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.history;
    final f = strings.fmt;
    final admin = app.me?.admin ?? false;
    final isHead = gen.n == space.headN;
    final free = space.lock == null || space.lock!.stale;
    // restore is offered only to admins and never for the current version
    final canOffer = admin && !isHead;
    final title = strings.versions.title(gen);
    return MsPanel(
      fillBody: scroll,
      raised: true,
      head: MsPanelHead(
        title: s.detailTitle,
        plain: true,
        leading: MsLevel(
          '#${gen.n}',
          tone: switch (gen.kind) {
            GenerationKind.push => MsLevelTone.accent,
            GenerationKind.autosave => MsLevelTone.info,
            GenerationKind.restore => MsLevelTone.warn,
          },
        ),
        actions: [
          MsTooltip(
            message: s.nextTip,
            child: MsButton.icon(
              icon: const RotatedBox(quarterTurns: 2, child: MsIcon(MsIcons.chevDown)),
              semanticLabel: s.next,
              size: MsButtonSize.sm,
              onPressed: onNewer,
            ),
          ),
          MsTooltip(
            message: s.prevTip,
            child: MsButton.icon(
              icon: const MsIcon(MsIcons.chevDown),
              semanticLabel: s.prev,
              size: MsButtonSize.sm,
              onPressed: onOlder,
            ),
          ),
        ],
      ),
      foot: [
        if (canOffer) ...[
          MsText.small(s.restoreQuestion(space.name), tone: MsTextTone.secondary),
          MsButton(
            label: s.restoreButton(gen.n),
            variant: MsButtonVariant.primary,
            icon: const MsIcon(MsIcons.history),
            onPressed: free && app.connection == Connection.online
                ? () => _restore(context, app)
                : null,
          ),
        ],
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PixelScope.of(context).d(16),
        children: [
          // the version message as it is, not uppercase like the header
          // label
          MsText.h3(title),
          // who, and below the name when, how much and from where
          Row(
            children: [
              MsAvatar(gen.author),
              SizedBox(width: PixelScope.of(context).d(12)),
              Expanded(
                child: MsStack(
                  gap: 4,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MsText(gen.author, weight: 700),
                    MsMeta([
                      f.whenLong(app.localTime(gen.ts), app.now()),
                      f.size(gen.stats.size),
                      strings.versions.files(gen.stats.files),
                      gen.parent > 0 ? s.fromN(gen.parent) : s.firstVersion,
                    ]),
                  ],
                ),
              ),
            ],
          ),
          // with the column as tall as the window, the files reach the bottom
          if (scroll)
            Expanded(
              child: FutureBuilder<GenerationDiff>(
                future: state.diff(gen.n),
                builder: (context, snap) => _diff(context, snap),
              ),
            )
          else
            FutureBuilder<GenerationDiff>(
              future: state.diff(gen.n),
              builder: (context, snap) => _diff(context, snap),
            ),
        ],
      ),
    );
  }

  Widget _diff(BuildContext context, AsyncSnapshot<GenerationDiff> snap) {
    final strings = context.s;
    final s = strings.history;
    if (snap.hasError) return MsText.small(strings.versions.diffError, tone: MsTextTone.err);
    final d = snap.data;
    if (d == null) return const MsSkeleton.text();
    final files = switch (tab) {
      _DiffTab.added => d.added,
      _DiffTab.changed => d.changed,
      _DiffTab.removed => d.removed,
    };
    final g = PixelScope.of(context);
    // filter inside a panel: a segmented selector like the others, the big
    // tabs stay for the page navigation
    final shown = scroll ? _filesShownScroll : _filesShown;
    final box = MsSlot(
      fill: scroll,
      padding: EdgeInsets.fromLTRB(g.d(12), g.d(8), g.d(12), g.d(8)),
      child: MsStack(
        gap: 8,
        children: [
          if (files.isEmpty) MsText.small(s.noFiles, tone: MsTextTone.secondary),
          for (final (path, size) in files.take(shown))
            Row(
              spacing: g.d(12),
              children: [
                Expanded(child: MsText.mono(path)),
                MsText.mono(strings.fmt.size(size), tone: MsTextTone.secondary),
              ],
            ),
          if (files.length > shown)
            MsText.small(s.andMore(files.length - shown), tone: MsTextTone.secondary),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: g.d(8),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: MsSegmented<_DiffTab>(
            expand: true,
            semanticLabel: strings.versions.diffWith(d.parent),
            value: tab,
            onChanged: onTab,
            segments: [
              MsSegment(
                value: _DiffTab.added,
                label: '${strings.versions.added} ${d.added.length}',
              ),
              MsSegment(
                value: _DiffTab.changed,
                label: '${strings.versions.changed} ${d.changed.length}',
              ),
              MsSegment(
                value: _DiffTab.removed,
                label: '${strings.versions.removed} ${d.removed.length}',
              ),
            ],
          ),
        ),
        if (scroll) Expanded(child: box) else box,
      ],
    );
  }

  Future<void> _restore(BuildContext context, AppState app) async {
    final strings = context.s;
    final s = strings.history;
    final next = space.headN + 1;
    final l = space.lock;
    final ok = await showMsDialog<bool>(
      context: context,
      builder: (ctx) => MsDialog(
        title: strings.versions.restoreTitle(gen.n),
        icon: const MsIcon(MsIcons.history),
        onDismiss: () => Navigator.of(ctx).pop(false),
        body: MsStack(
          children: [
            RichLine(
              strings.versions.restoreBody(
                gen,
                head: space.headN,
                when: strings.fmt.when(app.localTime(gen.ts), app.now()),
              ),
            ),
            MsFacts([MsFact(strings.versions.nextPlayer, strings.versions.startsFrom(next))]),
            MsText.small(
              l == null
                  ? s.lockFree(space.name)
                  : strings.versions.restoreBlocked(l.name, space.name),
              tone: MsTextTone.secondary,
            ),
          ],
        ),
        actions: [
          MsButton(
            label: strings.actions.cancel,
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          MsButton(
            label: strings.versions.restoreConfirm(next),
            variant: MsButtonVariant.primary,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final g = await app.restore(space.id, gen.n);
      if (context.mounted) toast(context, strings.versions.restored(gen.n, g.n));
      unawaited(state.loadHistory());
    } on Object catch (e) {
      if (context.mounted) {
        toast(context, s.restoreFailed, text: errorText(strings, e), tone: MsToastTone.err);
      }
    }
  }
}
