// Status in General: ZTNET, disk, Telegram, updates.

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../router.dart';
import '../../state/hub_state.dart';
import '../../widgets/page.dart';
import 'admin_data.dart';
import 'sections/system_section.dart';
import 'widgets/disk_level.dart';

/// Four boxes: ZTNET, disk, Telegram, updates.
class StatusStrip extends StatelessWidget {
  const StatusStrip();

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final d = AdminScope.of(context);
    final s = context.s;
    final a = s.admin;
    // icon centered on title and text, colored like the state; the pill next to
    // the title; everything wraps, no ellipsis
    Widget card(AdminSection sec, MsIconData icon, MsPill pill, String title, String text) =>
        MsCard(
          semanticLabel: '$title: $text',
          onTap: () => context.go(HubRoutes.adminSection(sec)),
          // in equal-height cards the content sits in the middle
          child: Align(
            alignment: Alignment.centerLeft,
            child: MsIconRow(
              icon: MsIcon(icon),
              tone: switch (pill.tone) {
                MsStatusTone.ok => MsTextTone.ok,
                MsStatusTone.warn => MsTextTone.warn,
                MsStatusTone.err => MsTextTone.err,
                MsStatusTone.info => MsTextTone.info,
                MsStatusTone.neutral => MsTextTone.secondary,
              },
              title: title,
              titleTrail: [pill],
              description: text,
            ),
          ),
        );
    final z = d.members?.ztnet;
    final admins = d.members?.members.where((m) => m.role == MemberRole.admin && m.authorized);
    final disk = d.usage?.disk ?? app.hub?.disk;
    final t = d.telegram;
    final sys = d.system;
    final cards = <Widget>[
      card(
        AdminSection.members,
        MsIcons.signal,
        switch (z?.state) {
          ZtnetState.ok => MsPill(a.pillOk, tone: MsStatusTone.ok),
          ZtnetState.error => MsPill(a.pillError, tone: MsStatusTone.err),
          _ => MsPill(a.pillOff),
        },
        a.statusZtnet,
        z == null ? '—' : a.ztnetSummary(z.members, admins?.length ?? 0),
      ),
      if (disk != null)
        card(
          AdminSection.history,
          MsIcons.disk,
          MsPill(s.fmt.percentSpaced(diskUsed(disk)), tone: diskTone(disk)),
          a.statusDisk,
          a.diskFree(s.fmt.size(disk.free)),
        ),
      card(
        AdminSection.telegram,
        MsIcons.bell,
        switch (t?.state) {
          TelegramState.active => MsPill(a.pillOk, tone: MsStatusTone.ok),
          TelegramState.error => MsPill(a.pillError, tone: MsStatusTone.err),
          TelegramState.incomplete => MsPill(a.tgIncomplete, tone: MsStatusTone.warn),
          _ => MsPill(a.pillOff),
        },
        a.statusTelegram,
        switch (t) {
          null => '—',
          TelegramStatus(state: TelegramState.disabled) => a.pillOff,
          TelegramStatus(lastSentAt: final at?) => a.tgLast(
            s.fmt.eventTime(app.localTime(at), app.now()),
          ),
          _ => a.tgNever,
        },
      ),
      card(
        AdminSection.system,
        MsIcons.download,
        switch (sys == null ? null : signingOf(sys.updates)) {
          SigningState.all => MsPill(a.pillOk, tone: MsStatusTone.ok),
          SigningState.some ||
          SigningState.unsigned => MsPill(a.pillError, tone: MsStatusTone.warn),
          _ => MsPill(a.pillOff),
        },
        a.statusUpdates,
        switch (sys == null ? null : signingOf(sys.updates)) {
          SigningState.all => a.updatesSigned(sys!.updates.length),
          SigningState.some || SigningState.unsigned => a.updatesUnsigned,
          SigningState.none => a.updatesNone,
          null => '—',
        },
      ),
    ];
    return Semantics(
      container: true,
      label: a.statusLabel,
      child: AutoGrid(minWidth: 200, equal: true, children: cards),
    );
  }
}
