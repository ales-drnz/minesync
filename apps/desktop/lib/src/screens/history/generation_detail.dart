// Detail of a version: who, when, the files that changed and the restore.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';
import '../common.dart';
import '../errors.dart';
import '../lazy_rows.dart';

/// Files shown per tab in the detail.
const _filesShown = 12;

/// Files shown when the list scrolls inside the column.
const _filesShownScroll = 300;

enum DiffTab { added, changed, removed }

class GenerationTitle extends StatelessWidget {
  const GenerationTitle({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final s = context.s.history;
    // the explanation is always below the title, as in the other sections
    return MsPageHead(title: s.title(space.name), text: s.intro);
  }
}

class GenerationDetail extends StatelessWidget {
  const GenerationDetail({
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
  final DiffTab tab;
  final ValueChanged<DiffTab> onTab;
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
    final body = [
      Row(
        spacing: PixelScope.of(context).d(8),
        children: [
          Expanded(child: MsText('#${gen.n}', role: MsTextRole.headline)),
          MsButton.icon(
            icon: MsIcons.arrowUp,
            label: s.next,
            size: MsButtonSize.small,
            onPressed: onNewer,
            tooltip: s.nextTip,
          ),
          MsButton.icon(
            icon: MsIcons.arrowDown,
            label: s.prev,
            size: MsButtonSize.small,
            onPressed: onOlder,
            tooltip: s.prevTip,
          ),
        ],
      ),
      // who, and below when, how much and from where
      Row(
        spacing: PixelScope.of(context).d(12),
        children: [
          MsAvatar(gen.author, cell: 6, decorative: true),
          Expanded(
            child: MsStack(
              gap: 0,
              children: [
                MsText(title, role: MsTextRole.titleS),
                MsText(
                  [
                    gen.author,
                    f.whenLong(app.localTime(gen.ts), app.now()),
                    f.size(gen.stats.size),
                    strings.versions.files(gen.stats.files),
                    gen.parent > 0 ? s.fromN(gen.parent) : s.firstVersion,
                  ].join(', '),
                  tone: MsTextTone.secondary,
                ),
              ],
            ),
          ),
        ],
      ),
    ];
    final diff = FutureBuilder<GenerationDiff>(future: state.diff(gen.n), builder: _diff);
    return Semantics(
      container: true,
      label: s.detailTitle,
      child: MsPane(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PixelScope.of(context).d(16),
          children: [
            ...body,
            // with the column as tall as the window, the files reach the bottom
            if (scroll) Expanded(child: diff) else diff,
            if (canOffer) ...[
              MsText(
                s.restoreQuestion(space.name),
                role: MsTextRole.bodyS,
                tone: MsTextTone.secondary,
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: MsButton(
                  label: s.restoreButton(gen.n),
                  variant: MsButtonVariant.primary,
                  icon: MsIcons.restore,
                  onPressed: free && app.connection == Connection.online
                      ? () => _restore(context, app)
                      : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _diff(BuildContext context, AsyncSnapshot<GenerationDiff> snap) {
    final strings = context.s;
    final s = strings.history;
    if (snap.hasError) return MsText(strings.versions.diffError, tone: MsTextTone.error);
    final d = snap.data;
    if (d == null) {
      return MsLoading(
        label: strings.actions.loading,
        child: const Align(
          alignment: AlignmentDirectional.topStart,
          child: MsSkeleton(part: .6, height: 16),
        ),
      );
    }
    final files = switch (tab) {
      DiffTab.added => d.added,
      DiffTab.changed => d.changed,
      DiffTab.removed => d.removed,
    };
    final g = PixelScope.of(context);
    // filter inside a panel: a segmented selector like the others, the big
    // tabs stay for the page navigation
    final shown = scroll ? _filesShownScroll : _filesShown;
    final list = LazyRows(
      // a tab has its own rows
      key: ValueKey(tab),
      count: files.length < shown ? files.length : shown,
      row: (context, i) {
        final (path, size) = files[i];
        return Row(
          spacing: g.d(12),
          children: [
            Expanded(child: MsText(path, role: MsTextRole.mono)),
            MsText(strings.fmt.size(size), role: MsTextRole.mono, tone: MsTextTone.secondary),
          ],
        );
      },
      builder: (context, rows, {required all}) => MsStack(
        gap: 8,
        children: [
          if (files.isEmpty) MsText(s.noFiles, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
          ...rows,
          if (all && files.length > shown)
            MsText(
              s.andMore(files.length - shown),
              role: MsTextRole.bodyS,
              tone: MsTextTone.secondary,
            ),
        ],
      ),
    );
    final box = MsSurface(
      color: MsTheme.colorsOf(context).surface,
      clip: true,
      child: scroll
          ? SingleChildScrollView(padding: EdgeInsets.all(g.d(12)), child: list)
          : Padding(padding: EdgeInsets.all(g.d(12)), child: list),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: g.d(8),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: MsSegmented<DiffTab>(
            semanticLabel: strings.versions.diffWith(d.parent),
            value: tab,
            onChanged: onTab,
            segments: [
              MsSegment(
                value: DiffTab.added,
                label: strings.versions.added,
                count: '${d.added.length}',
              ),
              MsSegment(
                value: DiffTab.changed,
                label: strings.versions.changed,
                count: '${d.changed.length}',
              ),
              MsSegment(
                value: DiffTab.removed,
                label: strings.versions.removed,
                count: '${d.removed.length}',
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
        icon: MsIcons.history,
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
            MsText(
              l == null
                  ? s.lockFree(space.name)
                  : strings.versions.restoreBlocked(l.name, space.name),
              role: MsTextRole.bodyS,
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
        toast(context, s.restoreFailed, detail: errorText(strings, e), error: true);
      }
    }
  }
}
