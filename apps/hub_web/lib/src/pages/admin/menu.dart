// Menu of the admin area: the sections with their figure, the servers.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show LockIcon, LockView;

import '../../l10n/l10n.dart';
import '../../router.dart';
import '../../state/hub_state.dart';
import '../../widgets/page.dart';
import 'admin_data.dart';
import 'admin_page.dart';
import 'widgets/disk_level.dart';

/// The sections, with what is worth seeing from outside (members, disk, servers
/// with own values, Telegram).
List<MsPageSection<AdminSection?>> adminSections(BuildContext context) {
  final app = HubStateScope.of(context);
  final d = AdminScope.of(context);
  final s = context.s;
  final a = s.admin;
  final disk = d.usage?.disk ?? app.hub?.disk;
  String? own(AdminSection sec) {
    final n = d.overriding(sec.slug).length;
    return n == 0 ? null : a.navOwn(n);
  }

  return [
    for (final sec in AdminSection.values)
      MsPageSection(
        value: sec,
        label: AdminPage.sectionLabel(a, sec),
        icon: AdminPage.sectionIcon(sec),
        heading: sec == AdminSection.values.first ? a.navHub : null,
        text: switch (sec) {
          AdminSection.members => a.access.membersLead,
          AdminSection.history => a.historyLead,
          AdminSection.sessions => a.sessionsLead,
          AdminSection.protection => a.protectionLead,
          AdminSection.exclusions => a.bot.exLead,
          AdminSection.system => a.access.systemLead,
          _ => null,
        },
        figure: switch (sec) {
          AdminSection.members => switch (d.members?.members.where((m) => m.authorized).length) {
            null => null,
            final n => '$n',
          },
          AdminSection.history => disk == null ? null : s.fmt.percentSpaced(diskUsed(disk)),
          AdminSection.sessions || AdminSection.protection => own(sec),
          AdminSection.telegram => switch (d.telegram?.state) {
            TelegramState.active => a.navActive,
            TelegramState.disabled => a.pillOff,
            TelegramState.incomplete => a.tgIncomplete,
            TelegramState.error => a.pillError,
            null => null,
          },
          _ => null,
        },
      ),
  ];
}

/// The servers, each with its own Administration tab.
List<Widget> serverLinks(BuildContext context) {
  final app = HubStateScope.of(context);
  final s = context.s;
  return [
    if (app.spaces.isNotEmpty) MsNavHeading(s.admin.navServers),
    for (final (sp, view) in [for (final sp in app.spaces) (sp, LockView.of(sp, me: app.me))])
      MsNavItem(
        label: sp.name,
        leading: SpaceIcon(id: sp.id, cell: 4),
        subtitle: view.label(s),
        trailing: LockIcon(view),
        onPressed: () => context.go(HubRoutes.server(sp.id, ServerTab.admin)),
      ),
  ];
}
