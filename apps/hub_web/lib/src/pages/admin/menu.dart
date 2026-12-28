// Sidebar of the admin area.

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../router.dart';
import '../../state/hub_state.dart';
import '../../widgets/page.dart';
import 'admin_data.dart';
import 'admin_page.dart';
import 'widgets/disk_level.dart';

/// Menu of sections and servers.
class AdminMenu extends StatelessWidget {
  const AdminMenu({required this.current, this.raised = true});

  /// null while searching: no full entry.
  final AdminSection? current;

  /// Inside the sidebar (true) or, when narrow, in a box.
  final bool raised;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final d = AdminScope.of(context);
    final s = context.s;
    final a = s.admin;
    final disk = d.usage?.disk ?? app.hub?.disk;
    Widget? trail(AdminSection sec) {
      switch (sec) {
        case AdminSection.members:
          final n = d.members?.members.where((m) => m.authorized).length;
          return n == null ? null : MsNavTrail(text: '$n');
        case AdminSection.history:
          if (disk == null) return null;
          final tone = diskTone(disk);
          final pct = s.fmt.percentSpaced(diskUsed(disk));
          // disk almost full: compact pill, as tall as the other entries
          return tone == MsStatusTone.ok
              ? MsNavTrail(text: pct)
              : MsCompact(child: MsPill(pct, tone: tone));
        case AdminSection.sessions || AdminSection.protection:
          final n = d.overriding(sec.slug).length;
          return n == 0 ? null : MsNavTrail(text: a.navOwn(n));
        case AdminSection.telegram:
          final t = d.telegram;
          if (t == null) return null;
          return MsNavTrail(
            text: switch (t.state) {
              TelegramState.active => a.navActive,
              TelegramState.disabled => a.pillOff,
              TelegramState.incomplete => a.tgIncomplete,
              TelegramState.error => a.pillError,
            },
          );
        default:
          return null;
      }
    }

    final g = PixelScope.of(context);
    final items = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MsSidebarSection(a.navHub),
        MsNav(
          children: [
            for (final sec in AdminSection.values)
              MsNavItem(
                label: sec == AdminSection.sessions
                    ? a.sessionsNav
                    : AdminPage.sectionLabel(a, sec),
                icon: MsIcon(AdminPage.sectionIcon(sec)),
                current: sec == current,
                trailing: trail(sec),
                onPressed: () => context.go(HubRoutes.adminSection(sec)),
              ),
          ],
        ),
        if (app.spaces.isNotEmpty) ...[
          const PixelGap(0, 8),
          MsSidebarSection(a.navServers),
          MsNav(
            children: [
              for (final sp in app.spaces)
                MsNavItem(
                  label: sp.name,
                  icon: MsTexture(textureFor(sp.id), width: g.d(16), height: g.d(16)),
                  trailing: MsNavTrail(
                    dot: sp.lock == null
                        ? MsNavDotKind.free
                        : sp.lock!.stale
                        ? MsNavDotKind.stale
                        : MsNavDotKind.play,
                  ),
                  onPressed: () => context.go(HubRoutes.server(sp.id, ServerTab.admin)),
                ),
            ],
          ),
        ],
      ],
    );
    // in the sidebar the landmark is given by MsSidebar
    if (raised) return items;
    return Semantics(
      container: true,
      label: a.navLabel,
      child: MsPanel(
        padding: MsPanelPadding.none,
        child: Padding(padding: EdgeInsets.all(g.d(8)), child: items),
      ),
    );
  }
}
