// Live Activity feed: filters (all, sessions, saves, admin), rows with time,
// word per type, sentence and server; «Show older» shows those
// already in memory and then asks the hub for the page with `before`.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../widgets/feedback.dart';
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

/// Color of an event's word: neutral for normal life (saves, games), yellow to
/// look at, red when something is wrong, accent for restores. This way the color
/// stands out only when needed.
MsTextTone eventTone(HubEvent e) => switch (e.type) {
  EventType.force when e.isResume => MsTextTone.secondary,
  EventType.force || EventType.gcError => MsTextTone.error,
  EventType.stale || EventType.telegramError => MsTextTone.stale,
  EventType.port => e.data['state'] == 'reachable' ? MsTextTone.secondary : MsTextTone.error,
  EventType.disk => e.data['level'] == 'full' ? MsTextTone.error : MsTextTone.stale,
  EventType.ztnet => e.data['state'] == 'ok' ? MsTextTone.secondary : MsTextTone.stale,
  EventType.restore || EventType.restoreFile => MsTextTone.accent,
  _ => MsTextTone.secondary,
};

/// Rows shown at first and at each «Show older».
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
    final now = app.now();
    final all = [
      for (final e in app.events)
        // the unlock after an upload is already stated by the save row
        if (matchesFilter(_filter, e.type) && !(e.type == EventType.unlock && e.isUpload)) e,
    ];
    final shown = all.take(_shown).toList();
    final canMore = all.length > _shown || (app.eventsMore && app.events.isNotEmpty);
    return MsStack(
      children: [
        MsSectionHead(o.activity),
        MsSegmented<ActivityFilter>(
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
        if (shown.isEmpty)
          MsText(o.noActivity, tone: MsTextTone.secondary)
        else
          Semantics(
            container: true,
            explicitChildNodes: true,
            label: o.activityList,
            child: MsStack(children: [for (final e in shown) _row(context, app, e, now)]),
          ),
        if (canMore)
          MsWrap(
            children: [
              MsButton(
                label: o.showOlder,
                icon: MsIcons.history,
                loading: app.loadingOlder,
                onPressed: app.loadingOlder ? null : () => _more(app, all.length),
              ),
            ],
          ),
      ],
    );
  }

  Widget _row(BuildContext context, HubState app, HubEvent e, DateTime now) {
    final s = context.s;
    final g = PixelScope.of(context);
    final sp = e.space == null ? null : app.space(e.space!);
    final name = sp?.name ?? e.space;
    // without the DNS address: in full and copyable it is on the server page
    final meta = s.events.meta(e, name);
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: g.d(64),
            child: MsText(
              s.fmt.eventTime(app.localTime(e.ts), now),
              role: MsTextRole.bodyS,
              tone: MsTextTone.secondary,
            ),
          ),
          Expanded(
            child: MsStack(
              gap: 0,
              children: [
                MsText(
                  s.events.badge(e.type, upload: e.isUpload, resume: e.isResume),
                  role: MsTextRole.labelS,
                  tone: eventTone(e),
                ),
                MsText.rich([
                  for (final p in s.events.text(e, name, s.fmt)) MsSpan(p.$1, strong: p.$2),
                ]),
                if (meta.isNotEmpty)
                  MsText(meta.join(', '), role: MsTextRole.bodyS, tone: MsTextTone.secondary),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
