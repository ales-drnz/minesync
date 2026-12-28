// A server's page: way back and the Overview, Players, Mods, History, Admin
// (admins only) tabs, each with its own URL `/server/<id>/<tab>`. Shared data
// lives in [ServerData] and updates live with the hub events.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../router.dart';
import '../../state/hub_state.dart';
import '../../widgets/page.dart';
import '../not_found_page.dart';
import 'admin/server_admin_tab.dart';
import 'history/history_tab.dart';
import 'mods/mods_tab.dart';
import 'overview/overview_tab.dart';
import 'players/players_tab.dart';
import 'server_data.dart';

class ServerPage extends StatelessWidget {
  const ServerPage({
    super.key,
    required this.id,
    this.tab = ServerTab.overview,
    this.mod,
    this.version,
  });

  final String id;
  final ServerTab tab;

  /// What the address has open in Mods and in History.
  final String? mod;
  final int? version;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s.server;
    final sp = app.space(id);
    if (sp == null && app.spacesLoaded) return const NotFoundPage();
    if (tab == ServerTab.admin && !app.isAdmin && app.me != null) return const NotFoundPage();
    final data = ServerData.of(app, id)..sync(sp, app.connections);
    final name = sp?.name ?? id;
    return ServerDataScope(
      data: data,
      child: Builder(
        builder: (context) {
          final d = ServerDataScope.of(context);
          final players = d.world.value?.players ?? 0;
          final mods = sp?.world?.mods ?? 0;
          final versions = d.details.value?.usage?.generations ?? sp?.headN ?? 0;
          return PageBody(
            title: '$name: ${tabLabel(s, tab)}',
            gap: 24,
            children: [
              MsStack(
                gap: 8,
                children: [
                  MsBackButton(label: s.crumb, onPressed: () => context.go(HubRoutes.overview)),
                  MsTabs<ServerTab>(
                    semanticLabel: s.tabsLabel(name),
                    value: tab,
                    tabs: [
                      for (final t in ServerTab.values)
                        if (t != ServerTab.admin || app.isAdmin)
                          MsTab(
                            value: t,
                            label: tabLabel(s, t),
                            count: switch (t) {
                              ServerTab.players when players > 0 => '$players',
                              ServerTab.mods when mods > 0 => '$mods',
                              ServerTab.history when versions > 0 => '$versions',
                              _ => null,
                            },
                          ),
                    ],
                    onChanged: (t) => context.go(HubRoutes.server(id, t)),
                  ),
                ],
              ),
              if (sp == null)
                MsLoading(
                  label: context.s.actions.loading,
                  child: const MsStack(
                    gap: 12,
                    children: [MsSkeleton(part: .6, height: 28), MsSkeleton()],
                  ),
                )
              else
                switch (tab) {
                  ServerTab.overview => ServerOverviewTab(space: sp),
                  ServerTab.players => PlayersTab(space: sp),
                  ServerTab.mods => ModsTab(space: sp, open: mod),
                  ServerTab.history => HistoryTab(space: sp, open: version),
                  ServerTab.admin => ServerAdminTab(space: sp),
                },
            ],
          );
        },
      ),
    );
  }

  static String tabLabel(ServerStrings s, ServerTab t) => switch (t) {
    ServerTab.overview => s.tabOverview,
    ServerTab.players => s.tabPlayers,
    ServerTab.mods => s.tabMods,
    ServerTab.history => s.tabHistory,
    ServerTab.admin => s.tabAdmin,
  };
}
