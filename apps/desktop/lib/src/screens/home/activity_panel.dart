// Hub activity on the home, with the older events on request.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import '../lazy_rows.dart';

/// Activity rows shown without «All activity».
const _feedShort = 6;

class ActivityPanel extends StatefulWidget {
  const ActivityPanel();

  @override
  State<ActivityPanel> createState() => _ActivityPanelState();
}

class _ActivityPanelState extends State<ActivityPanel> {
  var _all = false;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.home;
    final now = app.now();
    // the unlock after an upload is already told by the «… saved …» row
    final events = [
      for (final e in app.events)
        if (!(e.type == EventType.unlock && e.isUpload)) e,
    ];
    final shown = _all ? events : events.take(_feedShort).toList();
    final more = !app.olderEventsEnd && app.connection == Connection.online;
    final toggle = MsButton(
      label: _all ? s.showLess : s.showAll,
      variant: MsButtonVariant.ghost,
      size: MsButtonSize.sm,
      onPressed: () {
        setState(() => _all = !_all);
        // few rows in memory: the previous page is requested right away
        if (_all && more && events.length < 2 * _feedShort) {
          unawaited(app.loadOlderEvents());
        }
      },
    );
    final canToggle = events.length > _feedShort || more;
    // «All activity» in the panel head; the footer only for the full list
    // (older pages)
    return MsPanel(
      title: s.activity,
      padding: MsPanelPadding.none,
      actions: [if (canToggle) toggle],
      foot: [
        if (_all && app.olderEventsError != null)
          MsText.small(s.olderFailed, tone: MsTextTone.secondary),
        if (_all && more)
          MsButton(
            label: s.olderActivity,
            variant: MsButtonVariant.ghost,
            size: MsButtonSize.sm,
            icon: const MsIcon(MsIcons.history),
            loading: app.olderEventsLoading,
            onPressed: app.olderEventsLoading ? null : () => unawaited(app.loadOlderEvents()),
          ),
      ],
      // rows flush with the panel: their margin (16) is the head's
      child: shown.isEmpty
          ? Padding(
              padding: EdgeInsets.all(PixelScope.of(context).d(16)),
              child: MsText.small(s.noActivity, tone: MsTextTone.secondary),
            )
          : LazyRows(
              count: shown.length,
              row: (context, i) {
                final e = shown[i];
                return MsListRow(
                  lead: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: PixelScope.of(context).d(52),
                        child: MsText(
                          strings.fmt.eventTime(app.localTime(e.ts), now),
                          kind: MsTextKind.mono,
                          tone: MsTextTone.secondary,
                          maxLines: 1,
                        ),
                      ),
                      // fixed-width column: the text always starts at the same
                      // point
                      SizedBox(
                        width: PixelScope.of(context).d(116),
                        child: MsBadge(
                          strings.events.badge(e.type, upload: e.isUpload, resume: e.isResume),
                          kind: eventBadgeKind(e),
                        ),
                      ),
                    ],
                  ),
                  titleSpans: [
                    for (final p in strings.events.text(e, _serverName(app, e), strings.fmt))
                      MsSpan(p.$1, strong: p.$2),
                  ],
                  meta: listMeta(strings.events.meta(e, _serverName(app, e))),
                );
              },
              builder: (context, rows, {required all}) => MsList(flat: true, children: rows),
            ),
    );
  }
}

String? _serverName(AppState app, HubEvent e) => e.space == null ? null : app.space(e.space!)?.name;
