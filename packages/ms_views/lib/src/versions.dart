// The versions of a world.
import 'package:flutter/widgets.dart';
import 'package:ms_l10n/ui.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'scope.dart';

/// What the history can be narrowed to. Automatic saves are saves.
enum VersionFilter {
  all,
  saves,
  restores,
  problems;

  bool matches(GenerationSummary g) => switch (this) {
    all => true,
    saves => g.kind != GenerationKind.restore,
    restores => g.kind == GenerationKind.restore,
    problems => g.damaged.isNotEmpty,
  };

  String label(VersionStrings s) => switch (this) {
    all => s.filterAll,
    saves => s.filterSaves,
    restores => s.filterRestores,
    problems => s.filterProblems,
  };
}

/// A version: number, title, who and when, size and files changed, and one chip
/// at most: damaged files, or the version the world is at.
class VersionRow extends StatelessWidget {
  const VersionRow(
    this.version, {
    super.key,
    this.current = false,
    this.selected,
    this.trailing,
    this.below,
    this.onPressed,
  });

  final GenerationSummary version;

  /// The world is at this version.
  final bool current;

  /// Open beside the list or not; null where nothing opens beside it.
  final bool? selected;

  /// Buttons at the right, after the chip.
  final Widget? trailing;

  /// Under the text, as wide as it.
  final Widget? below;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final v = context.views;
    final s = v.strings;
    final g = PixelScope.of(context);
    final n = s.fmt.gen(version.n);
    final title = s.versions.title(version);
    final who = '${version.author}, ${v.when(version.ts)}';
    final t = version.stats;
    final what = [
      s.fmt.size(t.size),
      s.versions.filesChanged(t.added + t.changed + t.removed),
      ?version.restoredPath,
    ].join(', ');
    final bad = version.damaged.length;
    final chip = bad > 0
        ? s.versions.damaged(bad, regions: version.damaged.every((d) => _isRegion(d.path)))
        : current
        ? s.versions.current
        : null;
    Widget small(String t) => MsText(t, role: MsTextRole.bodyS, tone: MsTextTone.secondary);
    return MsRowBox(
      onPressed: onPressed,
      selected: onPressed == null ? null : selected,
      controls: trailing != null,
      semanticLabel: [n, title, who, what, ?chip].join(', '),
      child: Builder(
        builder: (context) {
          final text = ExcludeSemantics(
            child: Row(
              spacing: g.d(16),
              children: [
                ConstrainedBox(
                  // room for three digits, so that the texts start on one line
                  constraints: BoxConstraints(minWidth: g.d(64)),
                  child: MsText(n, role: MsTextRole.titleM),
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MsText(title, role: MsTextRole.label),
                      small(who),
                      small(what),
                    ],
                  ),
                ),
              ],
            ),
          );
          final mark = chip == null
              ? null
              : ExcludeSemantics(
                  child: MsChip(chip, tone: bad > 0 ? MsChipTone.warning : MsChipTone.good),
                );
          final row = mark == null && trailing == null
              ? text
              : MsSplitRow(
                  start: text,
                  end: MsWrap(end: true, children: [?mark, ?trailing]),
                  minStart: 200,
                );
          return below == null ? row : MsStack(gap: 12, children: [row, below!]);
        },
      ),
    );
  }
}

/// A file with a part of the map.
bool _isRegion(String path) => path.endsWith('.mca') || path.endsWith('.mcr');

/// Asks before [version] becomes the newest version of [space]. Off, with the
/// reason, while someone plays: build it from the state of the app, so that it
/// follows the lock while it is open.
class RestoreDialog extends StatelessWidget {
  const RestoreDialog({
    super.key,
    required this.space,
    required this.version,
    required this.onConfirm,
    required this.onCancel,
  });

  final SpaceSummary space;
  final GenerationSummary version;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  /// Whoever holds the lock of [space] and stops a restore; a holder who gives
  /// no signal does not.
  static LockHolder? blockerOf(SpaceSummary space) =>
      space.lock == null || space.lock!.stale ? null : space.lock;

  @override
  Widget build(BuildContext context) {
    final v = context.views;
    final s = v.strings;
    final next = space.headN + 1;
    final blocker = blockerOf(space);
    return MsDialog(
      icon: MsIcons.history,
      title: s.versions.restoreTitle(version.n),
      onDismiss: onCancel,
      body: MsStack(
        children: [
          MsText.rich(
            richSpans(s.versions.restoreBody(version, head: space.headN, when: v.when(version.ts))),
          ),
          MsFacts([MsFact(s.versions.nextPlayer, s.versions.startsFrom(next))]),
          if (blocker != null)
            MsAlert(
              tone: MsTone.stale,
              title: s.versions.restoreBlockedTitle,
              text: s.versions.restoreBlocked(
                blocker.name,
                space.name,
                uploading: blocker.info.action == 'push',
              ),
            ),
        ],
      ),
      actions: [
        MsButton(label: s.actions.cancel, onPressed: onCancel),
        MsButton(
          label: s.versions.restoreConfirm(next),
          variant: MsButtonVariant.primary,
          onPressed: blocker == null ? onConfirm : null,
        ),
      ],
    );
  }
}
