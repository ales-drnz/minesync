// Status in General: ZTNET, disk, Telegram, updates.

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show DiskLevel;

import '../../l10n/l10n.dart';
import '../../router.dart';
import '../../state/hub_state.dart';
import 'admin_data.dart';
import 'sections/system_section.dart';

/// Four boxes: ZTNET, disk, Telegram, updates.
class StatusStrip extends StatelessWidget {
  const StatusStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final d = AdminScope.of(context);
    final s = context.s;
    final a = s.admin;
    Widget card(AdminSection sec, (String, MsTone) state, String title, String text) {
      final tone = switch (state.$2) {
        MsTone.free => MsTextTone.free,
        MsTone.stale => MsTextTone.stale,
        MsTone.error => MsTextTone.error,
        _ => MsTextTone.secondary,
      };
      return MsRowBox(
        semanticLabel: '$title, ${state.$1}: $text',
        onPressed: () => context.go(HubRoutes.adminSection(sec)),
        child: ExcludeSemantics(
          child: MsStack(
            gap: 4,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MsText(title, role: MsTextRole.label),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: PixelScope.of(context).d(8),
                children: [
                  MsIcon(switch (state.$2) {
                    MsTone.free => MsIcons.check,
                    MsTone.stale || MsTone.error => MsIcons.warn,
                    _ => MsIcons.info,
                  }, color: msToneColor(context, tone)),
                  Flexible(
                    child: MsText(state.$1, role: MsTextRole.titleM, tone: tone),
                  ),
                ],
              ),
              MsText(text, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
            ],
          ),
        ),
      );
    }

    final z = d.members?.ztnet;
    final admins = d.members?.members.where((m) => m.role == MemberRole.admin && m.authorized);
    final disk = d.usage?.disk ?? app.hub?.disk;
    final t = d.telegram;
    final sys = d.system;
    final cards = <Widget>[
      card(
        AdminSection.members,
        switch (z?.state) {
          ZtnetState.ok => (a.pillOk, MsTone.free),
          ZtnetState.error => (a.pillError, MsTone.error),
          _ => (a.pillOff, MsTone.neutral),
        },
        a.statusZtnet,
        z == null ? '—' : a.ztnetSummary(z.members, admins?.length ?? 0),
      ),
      if (disk != null)
        card(
          AdminSection.history,
          (s.fmt.percentSpaced(diskUsed(disk)), DiskLevel.of(disk).tone),
          a.statusDisk,
          a.diskFree(s.fmt.size(disk.free)),
        ),
      card(
        AdminSection.telegram,
        switch (t?.state) {
          TelegramState.active => (a.pillOk, MsTone.free),
          TelegramState.error => (a.pillError, MsTone.error),
          TelegramState.incomplete => (a.tgIncomplete, MsTone.stale),
          _ => (a.pillOff, MsTone.neutral),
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
        switch (sys == null ? null : signingOf(sys.updates)) {
          SigningState.all => (a.pillOk, MsTone.free),
          SigningState.some || SigningState.unsigned => (a.pillError, MsTone.stale),
          _ => (a.pillOff, MsTone.neutral),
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
      explicitChildNodes: true,
      label: a.statusLabel,
      child: MsAutoGrid(
        // four in the pane of a narrow window, two on a phone
        minWidth: MediaQuery.textScalerOf(context).scale(144),
        gap: 4,
        children: cards,
      ),
    );
  }
}
