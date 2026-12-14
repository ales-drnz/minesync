// Live Activity feed: filters (all, sessions, saves, admin), rows with time,
// badge per type, sentence and server; "Mostra le precedenti" shows those
// already in memory and then asks the hub for the page with `before`.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../shell/feedback.dart';
import '../../state/hub_state.dart';

/// Feed filters.
enum ActivityFilter { all, sessions, saves, admin }

/// The event types of each filter.
bool matchesFilter(ActivityFilter f, String type) => switch (f) {
  ActivityFilter.all => true,
  ActivityFilter.sessions => const [
    EventType.lock,
    EventType.unlock,
    EventType.stale,
    EventType.force,
    EventType.port,
  ].contains(type),
  ActivityFilter.saves => const [
    EventType.push,
    EventType.restore,
    EventType.restoreFile,
    EventType.generationDelete,
  ].contains(type),
  ActivityFilter.admin => const [
    EventType.spaceCreate,
    EventType.spaceUpdate,
    EventType.spaceDelete,
    EventType.gc,
    EventType.gcError,
    EventType.disk,
    EventType.settings,
    EventType.memberRole,
    EventType.ztnet,
    EventType.telegramError,
  ].contains(type),
};

/// Badge color of an event, as in the app: neutral for normal life (saves,
/// games), yellow to look at, red when something is wrong, accent for restores.
/// This way the color stands out only when needed.
MsBadgeKind badgeKind(HubEvent e) => switch (e.type) {
  EventType.force when e.isResume => MsBadgeKind.neutral,
  EventType.force || EventType.gcError => MsBadgeKind.force,
  EventType.stale || EventType.telegramError => MsBadgeKind.disk,
  EventType.port => e.data['state'] == 'reachable' ? MsBadgeKind.neutral : MsBadgeKind.force,
  EventType.disk => e.data['level'] == 'full' ? MsBadgeKind.force : MsBadgeKind.disk,
  EventType.ztnet => e.data['state'] == 'ok' ? MsBadgeKind.neutral : MsBadgeKind.disk,
  EventType.restore || EventType.restoreFile => MsBadgeKind.restore,
  _ => MsBadgeKind.neutral,
};

/// Rows shown at first and at each "Mostra le precedenti".
const activityStep = 8;

class ActivityPanel extends StatefulWidget {
  const ActivityPanel({super.key});

  @override
  State<ActivityPanel> createState() => _ActivityPanelState();
}

class _ActivityPanelState extends State<ActivityPanel> {
  var _filter = ActivityFilter.all;
  var _shown = activityStep;

  Future<void> _more(HubState app, int available) async {
    if (_shown < available) {
      setState(() => _shown += activityStep * 2);
      return;
    }
    try {
      await app.loadOlderEvents();
      if (mounted) setState(() => _shown += activityStep * 2);
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final o = s.overview;
    final g = PixelScope.of(context);
    final now = app.now();
    final all = [
      for (final e in app.events)
        // the unlock after an upload is already stated by the save row
        if (matchesFilter(_filter, e.type) && !(e.type == EventType.unlock && e.isUpload)) e,
    ];
    final shown = all.take(_shown).toList();
    final canMore = all.length > _shown || (app.eventsMore && app.events.isNotEmpty);
    // body without margins: rows run edge to edge and their text starts at 16
    // like the head title; the filters have their own 16
    return MsPanel(
      title: o.activity,
      padding: MsPanelPadding.none,
      foot: [
        if (canMore)
          MsButton(
            label: o.showOlder,
            variant: MsButtonVariant.ghost,
            size: MsButtonSize.sm,
            icon: const MsIcon(MsIcons.history),
            loading: app.loadingOlder,
            onPressed: app.loadingOlder ? null : () => _more(app, all.length),
          ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // on narrow screens the filters scroll instead of leaving the panel
          Padding(
            padding: EdgeInsets.fromLTRB(g.d(16), g.d(16), g.d(16), g.d(8)),
            child: Align(
              alignment: Alignment.centerLeft,
              child: MsScrollX(
                child: MsSegmented<ActivityFilter>(
                  semanticLabel: o.filterLabel,
                  value: _filter,
                  segments: [
                    MsSegment(value: ActivityFilter.all, label: o.filterAll),
                    MsSegment(value: ActivityFilter.sessions, label: o.filterSessions),
                    MsSegment(value: ActivityFilter.saves, label: o.filterSaves),
                    MsSegment(value: ActivityFilter.admin, label: o.filterAdmin),
                  ],
                  onChanged: (f) => setState(() {
                    _filter = f;
                    _shown = activityStep;
                  }),
                ),
              ),
            ),
          ),
          if (shown.isEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(g.d(16), g.d(8), g.d(16), g.d(16)),
              child: MsText.small(o.noActivity, tone: MsTextTone.secondary),
            )
          else
            MsList(
              flat: true,
              semanticLabel: o.activityList,
              children: [for (final e in shown) _row(context, app, e, now)],
            ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, HubState app, HubEvent e, DateTime now) {
    final s = context.s;
    final g = PixelScope.of(context);
    final sp = e.space == null ? null : app.space(e.space!);
    final name = sp?.name ?? e.space;
    return _ActivityRow(
      lead: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: g.d(52),
            child: MsText(
              s.fmt.eventTime(app.localTime(e.ts), now),
              kind: MsTextKind.mono,
              tone: MsTextTone.secondary,
            ),
          ),
          // fixed-width column, as in the app: the text always starts at the
          // same point even with «Non risponde»
          SizedBox(
            width: g.d(116),
            child: Align(
              alignment: Alignment.centerLeft,
              child: MsBadge(
                s.events.badge(e.type, upload: e.isUpload, resume: e.isResume),
                kind: badgeKind(e),
              ),
            ),
          ),
        ],
      ),
      title: [for (final p in s.events.text(e, name, s.fmt)) MsSpan(p.$1, strong: p.$2)],
      // without the DNS address: in the panel's narrow column it would be cut;
      // in full and copyable it is on the server page
      meta: s.events.meta(e, name),
    );
  }
}

/// Feed row: like a list row (16 at the sides, 8 above and below, shadow
/// hairline at the bottom), but time and badge sit on the first line of the
/// text even when the sentence wraps. Compact badge (24), as tall as a row.
class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.lead, required this.title, required this.meta});

  final Widget lead;
  final List<MsSpan> title;
  final List<String> meta;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    return MergeSemantics(
      child: PixelFrame(
        minHeight: 48,
        // the 2 px hairline sits inside the bottom margin (10): 8 px are
        // visible above and below
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        centerY: true,
        repaintKey: c,
        painter: (p, w, h) {
          p.rect(0, 0, w, h, c.panel);
          p.rect(0, h - 2, w, 2, c.pxShadow);
        },
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MsCompact(child: lead),
            const PixelGap(16, 0),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MsText.rich(title),
                  if (meta.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: PixelScope.of(context).d(2)),
                      child: MsMeta(meta),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
