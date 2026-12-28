// Serious notices at the top of the session: server taken or deleted, hub
// full or unreachable, the session that did not start.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import '../errors.dart';

/// Serious notices of [s], the most urgent first. [onRetry] starts it again.
List<Widget> sessionAlerts(
  BuildContext context,
  SessionController s, {
  required VoidCallback onRetry,
}) {
  final t = context.s.session;
  final d = context.s.sessionDialogs;
  final out = <Widget>[];
  final saved = s.lastSaved;
  String facts(String todo) => [
    '${t.safeOnHub}: ${t.safeOnHubValue(saved == null ? null : context.s.fmt.clock(saved.at))}',
    '${t.onlyHere}: ${t.onlyHereValue(s.folder)}',
    if (todo.isNotEmpty) '${t.whatToDo}: $todo',
  ].join('\n');
  String details(String kind) => [
    'MineSync $minesyncVersion',
    '${s.name} (${s.space})',
    kind,
    if (s.alertAt != null) context.s.fmt.clockSeconds(s.alertAt!),
    if (saved != null) '#${saved.n}',
    s.folder,
  ].join(', ');
  for (final kind in ['lockLost', 'spaceGone']) {
    if (!s.alerts.contains(kind)) continue;
    final lost = kind == 'lockLost';
    out.add(
      MsAlert(
        tone: MsAlertTone.err,
        icon: const MsIcon(MsIcons.lock),
        title: lost ? t.lockLostTitle(s.name) : t.spaceGoneTitle(s.name),
        text:
            '${lost ? t.lockLostText(s.name) : t.spaceGoneText(s.name)}\n\n'
            '${facts(lost ? t.lockLostTodo : '')}',
        actions: [
          MsButton(
            label: t.details,
            semanticLabel: t.detailsLabel,
            size: MsButtonSize.sm,
            variant: MsButtonVariant.ghost,
            icon: const MsIcon(MsIcons.copy),
            onPressed: () => copyText(context, details(kind), context.s.actions.copied),
          ),
        ],
      ),
    );
  }
  if (s.alerts.contains('hubDiskFull')) {
    out.add(
      MsAlert(
        tone: MsAlertTone.warn,
        icon: const MsIcon(MsIcons.disk),
        title: t.hubFullTitle,
        text: t.hubFullText,
      ),
    );
  }
  if (s.hubUnreachable && s.active) {
    out.add(
      MsAlert(
        tone: MsAlertTone.warn,
        icon: const MsIcon(MsIcons.signal),
        title: t.hubLostTitle,
        text: '${t.hubLostText}\n${t.hubLostKeepOpen}',
      ),
    );
  }
  final e = s.error;
  if (s.phase == SessionPhase.failed && e != null && s.alerts.isEmpty) {
    out.add(
      MsAlert(
        tone: MsAlertTone.err,
        icon: const MsIcon(MsIcons.warn),
        title: t.headFailed(s.name),
        text: switch (e) {
          JavaMissing(:final required) => d.javaText(s.name, required),
          NoLaunchFound() => d.noLaunchText,
          EulaDeclined() => d.eulaDeclinedText,
          GuardMissing() => d.guardMissingText,
          ServerStillRunning() => d.serverStillRunningText,
          _ => errorText(context.s, e),
        },
        actions: [
          MsButton(
            label: context.s.actions.retry,
            size: MsButtonSize.sm,
            icon: const MsIcon(MsIcons.refresh),
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
  if (s.phase == SessionPhase.conflict) {
    out.add(
      MsAlert(
        tone: MsAlertTone.warn,
        icon: const MsIcon(MsIcons.warn),
        title: t.headConflict,
        text: t.subConflict,
      ),
    );
  }
  return out;
}
