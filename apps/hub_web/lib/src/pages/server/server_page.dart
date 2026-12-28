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
  const ServerPage({super.key, required this.id, this.tab = ServerTab.overview});

  final String id;
  final ServerTab tab;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s.server;
    final sp = app.space(id);
    if (sp == null && app.spacesLoaded) return const NotFoundPage();
    if (tab == ServerTab.admin && !app.isAdmin && app.me != null) return const NotFoundPage();
    final data = ServerData.of(app, id)..sync(sp);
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
                  _Reveal(
                    at: tab.index / (ServerTab.values.length - 1),
                    child: MsTabs<ServerTab>(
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
                  ServerTab.mods => ModsTab(space: sp),
                  ServerTab.history => HistoryTab(space: sp),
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

/// Tabs that do not fit start scrolled to the chosen one: [at] goes from 0, the
/// first, to 1, the last.
class _Reveal extends StatefulWidget {
  const _Reveal({required this.at, required this.child});
  final double at;
  final Widget child;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> {
  @override
  void initState() {
    super.initState();
    _scroll();
  }

  @override
  void didUpdateWidget(_Reveal old) {
    super.didUpdateWidget(old);
    if (old.at != widget.at) _scroll();
  }

  void _scroll() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    void visit(Element e) {
      if (e case StatefulElement(:final ScrollableState state)) {
        state.position.jumpTo(state.position.maxScrollExtent * widget.at);
      } else {
        e.visitChildElements(visit);
      }
    }

    context.visitChildElements(visit);
  });

  @override
  Widget build(BuildContext context) => widget.child;
}
