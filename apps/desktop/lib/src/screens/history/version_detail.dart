// The version open beside the list: who, when, the files that changed and the
// restore, for admins.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';
import '../errors.dart';
import '../lazy_rows.dart';

/// Files of a tab shown in the page.
const _filesShown = 12;

/// Files shown when they have their own scroll.
const _filesShownScroll = 300;

enum DiffTab { added, changed, removed }

class VersionDetail extends StatelessWidget {
  const VersionDetail({
    super.key,
    required this.space,
    required this.state,
    required this.version,
    required this.tab,
    required this.onTab,
    required this.onNewer,
    required this.onOlder,
    this.scroll = false,
  });

  final SpaceSummary space;
  final SpaceState state;
  final GenerationSummary version;
  final DiffTab tab;
  final ValueChanged<DiffTab> onTab;
  final VoidCallback? onNewer;
  final VoidCallback? onOlder;

  /// At most as tall as the column: the files scroll, the button stays in sight.
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.history;
    final v = version;
    final g = PixelScope.of(context);
    final blocker = RestoreDialog.blockerOf(space);
    // only admins restore, and never the version the world is at
    final canOffer = (app.me?.admin ?? false) && v.n != space.headN;
    final diff = FutureBuilder<GenerationDiff>(future: state.diff(v.n), builder: _diff);
    return Semantics(
      container: true,
      label: s.detailTitle,
      child: MsPane(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: g.d(16),
          children: [
            Row(
              spacing: g.d(8),
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: MsText(strings.fmt.gen(v.n), role: MsTextRole.display),
                  ),
                ),
                MsButton.icon(icon: MsIcons.arrowDown, label: s.prev, onPressed: onOlder),
                MsButton.icon(icon: MsIcons.arrowUp, label: s.next, onPressed: onNewer),
              ],
            ),
            Row(
              spacing: g.d(12),
              children: [
                MsAvatar(v.author, cell: 6, decorative: true),
                Expanded(
                  child: MsStack(
                    gap: 0,
                    children: [
                      MsText(strings.versions.title(v), role: MsTextRole.titleS),
                      MsText(
                        '${v.author}, ${ViewsScope.of(context).when(v.ts)}',
                        tone: MsTextTone.secondary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            MsText(
              s.about(
                strings.fmt.size(v.stats.size),
                strings.versions.files(v.stats.files),
                v.parent,
              ),
            ),
            if (v.damaged.isNotEmpty)
              MsAlert(
                tone: MsTone.stale,
                title: strings.versions.damaged(
                  v.damaged.length,
                  // only the regions have their parts counted
                  regions: v.damaged.every((d) => d.total != null),
                ),
                body: MsStack(
                  gap: 4,
                  children: [
                    for (final d in v.damaged.take(_damagedShown))
                      MsStack(
                        gap: 0,
                        children: [
                          MsText(d.path, role: MsTextRole.mono),
                          if (d.bad case final bad? when d.total != null)
                            MsText(s.chunks(bad, d.total!)),
                        ],
                      ),
                    if (v.damaged.length > _damagedShown)
                      MsText(s.andMore(v.damaged.length - _damagedShown)),
                  ],
                ),
              ),
            if (scroll) Flexible(child: diff) else diff,
            if (canOffer) ...[
              if (blocker != null)
                MsText(
                  strings.versions.restoreBlocked(
                    blocker.name,
                    space.name,
                    uploading: blocker.info.action == 'push',
                  ),
                  tone: MsTextTone.secondary,
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                heightFactor: 1,
                child: MsButton(
                  label: s.restoreButton(v.n),
                  variant: MsButtonVariant.primary,
                  size: MsButtonSize.large,
                  icon: MsIcons.restore,
                  onPressed: blocker == null && app.connection == Connection.online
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
    final g = PixelScope.of(context);
    if (snap.hasError) return MsText(strings.versions.diffError, tone: MsTextTone.error);
    final d = snap.data;
    if (d == null) {
      return MsLoading(
        label: strings.actions.loading,
        child: const MsStack(gap: 8, children: [MsSkeleton(height: 40), MsSkeleton(height: 96)]),
      );
    }
    final files = switch (tab) {
      DiffTab.added => d.added,
      DiffTab.changed => d.changed,
      DiffTab.removed => d.removed,
    };
    final shown = scroll ? _filesShownScroll : _filesShown;
    final list = Padding(
      padding: EdgeInsets.all(g.d(16)),
      child: LazyRows(
        // a tab has its own rows
        key: ValueKey(tab),
        count: files.length < shown ? files.length : shown,
        row: (context, i) {
          final (path, size) = files[i];
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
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
            if (files.isEmpty) MsText(s.noFiles, tone: MsTextTone.secondary),
            ...rows,
            if (all && files.length > shown)
              MsText(s.andMore(files.length - shown), tone: MsTextTone.secondary),
          ],
        ),
      ),
    );
    final box = MsSurface(
      color: MsTheme.colorsOf(context).surface,
      clip: true,
      child: scroll ? SingleChildScrollView(child: list) : list,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: g.d(4),
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          heightFactor: 1,
          child: MsSegmented<DiffTab>(
            semanticLabel: strings.versions.diffWith(d.parent),
            value: tab,
            onChanged: onTab,
            segments: [
              for (final (value, label, list) in [
                (DiffTab.added, strings.versions.added, d.added),
                (DiffTab.changed, strings.versions.changed, d.changed),
                (DiffTab.removed, strings.versions.removed, d.removed),
              ])
                MsSegment(value: value, label: label, count: '${list.length}'),
            ],
          ),
        ),
        if (scroll) Flexible(child: box) else box,
      ],
    );
  }

  Future<void> _restore(BuildContext context, AppState app) async {
    final strings = context.s;
    final ok = await showMsDialog<bool>(
      context: context,
      // from the state of the app: it follows the lock while it is open
      builder: (ctx) => RestoreDialog(
        space: AppStateScope.of(ctx).space(space.id) ?? space,
        version: version,
        onCancel: () => Navigator.of(ctx).pop(false),
        onConfirm: () => Navigator.of(ctx).pop(true),
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final restored = await app.restore(space.id, version.n);
      if (context.mounted) toast(context, strings.versions.restored(version.n, restored.n));
      unawaited(state.loadHistory());
    } on Object catch (e) {
      if (context.mounted) {
        toast(context, strings.history.restoreFailed, detail: errorText(strings, e), error: true);
      }
    }
  }
}

/// Damaged files named; the others are counted.
const _damagedShown = 3;
