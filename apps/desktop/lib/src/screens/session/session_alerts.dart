// Serious notices at the top of the session: server taken or deleted, last save
// not uploaded, hub full or unreachable, server that lags. None can be closed:
// each goes away with its cause, or with the session.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import 'session_status.dart';

/// Serious notices of [s], the most urgent first.
List<Widget> sessionAlerts(BuildContext context, SessionController s) {
  final t = context.s.session;
  final d = context.s.sessionDialogs;
  final gone = s.alerts.contains('spaceGone');
  final full = s.alerts.contains('hubDiskFull');
  return [
    if (gone)
      _WorldAlert(
        session: s,
        kind: 'spaceGone',
        title: t.spaceGoneTitle(s.name),
        text: t.spaceGoneText(s.name),
      )
    else if (s.alerts.contains('lockLost'))
      _WorldAlert(
        session: s,
        kind: 'lockLost',
        title: t.lockLostTitle(s.name),
        text: t.lockLostText(s.name),
        todo: t.lockLostTodo,
      )
    else if (leftBehind(s))
      _WorldAlert(
        session: s,
        kind: 'finalPushFailed',
        title: d.notUploadedTitle,
        text: d.endedNotUploaded(s.name),
        todo: d.notUploadedTodo(hubFull: full),
      ),
    if (full && s.active)
      MsAlert(tone: MsTone.stale, icon: MsIcons.disk, title: t.hubFullTitle, text: t.hubFullText),
    if (s.hubUnreachable && s.active)
      MsAlert(
        tone: MsTone.stale,
        icon: MsIcons.signal,
        title: switch (s.phase) {
          SessionPhase.running || SessionPhase.saving => t.hubLostTitle,
          _ => context.s.link.offline,
        },
        text: t.hubLostText,
      ),
  ];
}

/// The world is in two places, or only here: what is safe, what is not and what
/// to do.
class _WorldAlert extends StatelessWidget {
  const _WorldAlert({
    required this.session,
    required this.kind,
    required this.title,
    required this.text,
    this.todo,
  });

  final SessionController session;

  /// As in the log, for the details to copy.
  final String kind;
  final String title;
  final String text;
  final String? todo;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final t = context.s.session;
    final f = context.s.fmt;
    final saved = s.lastSaved;
    final details = [
      'MineSync $minesyncVersion',
      '${s.name} (${s.space})',
      kind,
      if (s.alertAt ?? s.endedAt case final at?) f.clockSeconds(at),
      if (saved != null) '#${saved.n}',
      s.folder,
    ].join(', ');
    return MsAlert(
      tone: MsTone.error,
      icon: kind == 'finalPushFailed' ? MsIcons.upload : MsIcons.lock,
      title: title,
      text: text,
      body: MsFacts([
        if (kind != 'spaceGone')
          MsFact(t.safeOnHub, t.safeOnHubValue(saved == null ? null : f.clock(saved.at))),
        MsFact(t.onlyHere, t.onlyHereValue(s.folder, all: kind == 'spaceGone')),
        if (todo != null) MsFact(t.whatToDo, todo),
      ]),
      actions: [
        MsButton(
          label: t.copyDetails,
          icon: MsIcons.copy,
          onPressed: () => copyText(context, details, done: context.s.actions.copied),
        ),
      ],
    );
  }
}

/// The server does not keep up. It goes away by itself after a while.
class LagNotice extends StatelessWidget {
  const LagNotice({super.key, required this.session});

  final SessionController session;

  @override
  Widget build(BuildContext context) => Ticking(
    every: const Duration(seconds: 10),
    builder: (context) {
      final ms = session.active ? session.lagMs : null;
      if (ms == null) return const SizedBox.shrink();
      final t = context.s.session;
      return Padding(
        padding: EdgeInsets.only(bottom: PixelScope.of(context).d(24)),
        child: MsAlert(tone: MsTone.stale, title: t.lagTitle, text: t.lagText(ms / 1000)),
      );
    },
  );
}
