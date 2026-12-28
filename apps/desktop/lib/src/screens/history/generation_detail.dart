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
      DiffTab.added => d.added,
      DiffTab.changed => d.changed,
      DiffTab.removed => d.removed,
    };
    final g = PixelScope.of(context);
    // filter inside a panel: a segmented selector like the others, the big
    // tabs stay for the page navigation
    final shown = scroll ? _filesShownScroll : _filesShown;
    final box = MsSlot(
      fill: scroll,
      padding: EdgeInsets.fromLTRB(g.d(12), g.d(8), g.d(12), g.d(8)),
      child: LazyRows(
        // a tab has its own rows
        key: ValueKey(tab),
        count: files.length < shown ? files.length : shown,
        row: (context, i) {
          final (path, size) = files[i];
          return Row(
            spacing: g.d(12),
            children: [
              Expanded(child: MsText.mono(path)),
              MsText.mono(strings.fmt.size(size), tone: MsTextTone.secondary),
            ],
          );
        },
        builder: (context, rows, {required all}) => MsStack(
          gap: 8,
          children: [
            if (files.isEmpty) MsText.small(s.noFiles, tone: MsTextTone.secondary),
            ...rows,
            if (all && files.length > shown)
              MsText.small(s.andMore(files.length - shown), tone: MsTextTone.secondary),
          ],
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: g.d(8),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: MsSegmented<DiffTab>(
            expand: true,
            semanticLabel: strings.versions.diffWith(d.parent),
            value: tab,
            onChanged: onTab,
            segments: [
              MsSegment(value: DiffTab.added, label: '${strings.versions.added} ${d.added.length}'),
              MsSegment(
                value: DiffTab.changed,
                label: '${strings.versions.changed} ${d.changed.length}',
              ),
              MsSegment(
                value: DiffTab.removed,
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
