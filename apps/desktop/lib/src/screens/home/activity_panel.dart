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
      variant: MsButtonVariant.text,
      size: MsButtonSize.small,
      onPressed: () {
        setState(() => _all = !_all);
        // few rows in memory: the previous page is requested right away
        if (_all && more && events.length < 2 * _feedShort) {
          unawaited(app.loadOlderEvents());
        }
      },
    );
    final canToggle = events.length > _feedShort || more;
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(s.activity, trailing: canToggle ? toggle : null),
        if (shown.isEmpty)
          MsText(s.noActivity, tone: MsTextTone.secondary)
        else
          LazyRows(
            count: shown.length,
            row: (context, i) => _ActivityRow(shown[i], now: now),
            builder: (context, rows, {required all}) => MsStack(children: rows),
          ),
        // the older pages, only under the full list
        if (_all && app.olderEventsError != null)
          MsText(s.olderFailed, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
        if (_all && more)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: MsButton(
              label: s.olderActivity,
              variant: MsButtonVariant.text,
              icon: MsIcons.history,
              loading: app.olderEventsLoading,
              onPressed: () => unawaited(app.loadOlderEvents()),
            ),
          ),
      ],
    );
  }
}

/// What happened, with when and the details below. The icon says the kind.
class _ActivityRow extends StatelessWidget {
  const _ActivityRow(this.event, {required this.now});
  final HubEvent event;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final e = event;
    final server = e.space == null ? null : app.space(e.space!)?.name;
    final tone = eventTone(e);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: PixelScope.of(context).d(12),
      children: [
        MsIcon(_icon(e, tone), color: msToneColor(context, tone)),
        Expanded(
          child: MsStack(
            gap: 0,
            children: [
              RichLine(strings.events.text(e, server, strings.fmt)),
              MsText(
                [
                  strings.fmt.eventTime(app.localTime(e.ts), now),
                  ...strings.events.meta(e, server),
                ].join(', '),
                role: MsTextRole.bodyS,
                tone: MsTextTone.secondary,
              ),
            ],
          ),
        ),
      ],
    );
  }

  static MsIconData _icon(HubEvent e, MsTextTone tone) => switch (e.type) {
    EventType.lock => e.isUpload ? MsIcons.upload : MsIcons.play,
    EventType.unlock => MsIcons.stop,
    EventType.push => MsIcons.save,
    EventType.restore || EventType.restoreFile => MsIcons.restore,
    EventType.gc => MsIcons.trash,
    _ => tone == MsTextTone.secondary ? MsIcons.info : MsIcons.warn,
  };
}

/// Colour of an event: none for normal life (saves, games), a warning to look
/// at, the error when something is wrong. This way it is noticed only when
/// needed.
MsTextTone eventTone(HubEvent e) => switch (e.type) {
  // one's own hung session resumed: nothing wrong
  EventType.force when e.isResume => MsTextTone.secondary,
  EventType.force || EventType.gcError => MsTextTone.error,
  EventType.stale || EventType.telegramError => MsTextTone.stale,
  EventType.port => e.data['state'] == 'reachable' ? MsTextTone.secondary : MsTextTone.error,
  EventType.disk => e.data['level'] == 'full' ? MsTextTone.error : MsTextTone.stale,
  EventType.ztnet => e.data['state'] == 'ok' ? MsTextTone.secondary : MsTextTone.stale,
  _ => MsTextTone.secondary,
};
