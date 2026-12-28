// What happened on the hub.
import 'package:flutter/widgets.dart';
import 'package:ms_l10n/ui.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'scope.dart';

/// Rows of activity shown at first, and added by "Show older".
const activityStep = 6;

/// What the activity can be narrowed to.
enum ActivityFilter {
  all({}),
  sessions({EventType.lock, EventType.unlock, EventType.stale, EventType.force, EventType.port}),
  saves({EventType.push, EventType.restore, EventType.restoreFile, EventType.generationDelete}),
  admin({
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
  });

  const ActivityFilter(this._types);

  final Set<String> _types;

  /// The [events] to show, in their order. The end of an upload is never one of
  /// them: the row of the save says it.
  List<HubEvent> of(Iterable<HubEvent> events) => [
    for (final e in events)
      if ((this == all || _types.contains(e.type)) && !(e.type == EventType.unlock && e.isUpload))
        e,
  ];

  String label(EventStrings s) => switch (this) {
    all => s.filterAll,
    sessions => s.filterSessions,
    saves => s.filterSaves,
    admin => s.filterAdmin,
  };
}

(MsIconData, MsTextTone) _look(HubEvent e) => switch (e.type) {
  EventType.push => (MsIcons.save, MsTextTone.secondary),
  EventType.lock when e.isUpload => (MsIcons.upload, MsTextTone.play),
  EventType.lock => (MsIcons.play, MsTextTone.play),
  EventType.force when e.isResume => (MsIcons.play, MsTextTone.play),
  EventType.force => (MsIcons.unlock, MsTextTone.error),
  EventType.unlock => (MsIcons.stop, MsTextTone.secondary),
  EventType.stale => (MsIcons.wait, MsTextTone.stale),
  EventType.port when e.data['state'] == 'reachable' => (MsIcons.check, MsTextTone.secondary),
  EventType.port => (MsIcons.warn, MsTextTone.stale),
  EventType.restore || EventType.restoreFile => (MsIcons.history, MsTextTone.free),
  EventType.generationDelete || EventType.gc => (MsIcons.trash, MsTextTone.secondary),
  EventType.gcError => (MsIcons.trash, MsTextTone.error),
  EventType.spaceCreate => (MsIcons.plus, MsTextTone.secondary),
  EventType.spaceDelete => (MsIcons.trash, MsTextTone.secondary),
  EventType.spaceUpdate => (MsIcons.server, MsTextTone.secondary),
  EventType.disk => (MsIcons.disk, e.data['level'] == 'full' ? MsTextTone.error : MsTextTone.stale),
  EventType.settings => (MsIcons.gear, MsTextTone.secondary),
  EventType.memberRole => (MsIcons.shield, MsTextTone.secondary),
  EventType.ztnet => (
    MsIcons.globe,
    e.data['state'] == 'ok' ? MsTextTone.secondary : MsTextTone.stale,
  ),
  EventType.telegramError => (MsIcons.bell, MsTextTone.stale),
  _ => (MsIcons.info, MsTextTone.secondary),
};

/// Something that happened: icon, sentence, then time, server, and kind and size
/// of a save.
class ActivityRow extends StatelessWidget {
  const ActivityRow(this.event, {super.key, this.server, this.showServer = true});

  final HubEvent event;

  /// Name of the server of [event]; without it the row says its id.
  final String? server;

  /// False in a list about one server.
  final bool showServer;

  @override
  Widget build(BuildContext context) {
    final v = context.views;
    final s = v.strings;
    final g = PixelScope.of(context);
    final (icon, tone) = _look(event);
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: g.d(12),
        children: [
          MsIcon(icon, color: msToneColor(context, tone)),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MsText.rich(richSpans(s.events.text(event, server, s.fmt))),
                MsText(
                  [
                    s.fmt.eventTime(v.localTime(event.ts), v.now()),
                    ...s.events.meta(event, server, showServer: showServer),
                  ].join(', '),
                  role: MsTextRole.bodyS,
                  tone: MsTextTone.secondary,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The activity: title, filters, rows and "Show older".
class ActivityPanel extends StatelessWidget {
  const ActivityPanel({
    super.key,
    required this.events,
    required this.serverName,
    required this.filter,
    required this.onFilter,
    required this.onOlder,
    this.limit = activityStep,
    this.hasOlder = false,
    this.loading = false,
    this.failed = false,
  });

  /// All those in memory, the newest first.
  final List<HubEvent> events;

  /// Name of a server from its id, null if it is no longer there.
  final String? Function(String id) serverName;
  final ActivityFilter filter;

  /// The page also goes back to [limit] = [activityStep].
  final ValueChanged<ActivityFilter> onFilter;

  /// The page raises [limit], and reads older events from the hub when those in
  /// memory are over.
  final VoidCallback onOlder;

  /// How many rows at most.
  final int limit;

  /// The hub has older events.
  final bool hasOlder;

  /// Older events are being read.
  final bool loading;

  /// Reading them failed.
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final s = context.views.strings.events;
    final rows = filter.of(events);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MsSectionHead(s.title),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: MsSegmented<ActivityFilter>(
            semanticLabel: s.filterLabel,
            value: filter,
            segments: [
              for (final f in ActivityFilter.values) MsSegment(value: f, label: f.label(s)),
            ],
            onChanged: onFilter,
          ),
        ),
        SizedBox(height: PixelScope.of(context).d(16)),
        if (rows.isEmpty)
          MsText(s.none, tone: MsTextTone.secondary)
        else
          Semantics(
            container: true,
            explicitChildNodes: true,
            label: s.title,
            child: MsStack(
              children: [
                for (final e in rows.take(limit))
                  ActivityRow(
                    e,
                    key: ValueKey(e.seq),
                    server: e.space == null ? null : serverName(e.space!),
                  ),
              ],
            ),
          ),
        if (failed)
          Padding(
            padding: EdgeInsets.only(top: PixelScope.of(context).d(16)),
            child: Semantics(
              liveRegion: true,
              child: MsText(s.olderFailed, tone: MsTextTone.secondary),
            ),
          ),
        if (rows.length > limit || hasOlder)
          Padding(
            padding: EdgeInsets.only(top: PixelScope.of(context).d(16)),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: MsButton(
                label: s.older,
                loading: loading,
                onPressed: loading ? null : onOlder,
              ),
            ),
          ),
      ],
    );
  }
}
