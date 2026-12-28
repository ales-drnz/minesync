// A server's page: way back, header (picture, name, version, loader, mods and
// space, lock, HEAD zip) and the Overview, Players, Mods,
// History, Administration (admin only) tabs, each with its own URL
// `/server/<id>/<tab>`. Shared data lives in [ServerData] and updates live with
// the hub events.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show LockBadge, LockView;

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
    // the Administration tab is for admins only
    if (tab == ServerTab.admin && !app.isAdmin && app.me != null) return const NotFoundPage();
    final data = ServerData.of(app, id)..sync(sp);
    final name = sp?.name ?? id;
    return ServerDataScope(
      data: data,
      child: Builder(
        builder: (context) {
          final d = ServerDataScope.of(context);
          final world = d.world.value;
          final gens = d.details.value?.usage?.generations ?? sp?.headN;
          return PageBody(
            title: '$name: ${tabLabel(s, tab)}',
            children: [
              MsStack(
                children: [
                  _Heading(id: id, space: sp, name: name),
                  MsTabs<ServerTab>(
                    semanticLabel: s.tabsLabel(name),
                    value: tab,
                    tabs: [
                      for (final t in ServerTab.values)
                        if (t != ServerTab.admin || app.isAdmin)
                          MsTab(
                            value: t,
                            label: tabLabel(s, t),
                            icon: t == ServerTab.admin ? MsIcons.shield : null,
                            count: switch (t) {
                              ServerTab.players when (world?.players ?? 0) > 0 =>
                                '${world!.players}',
                              ServerTab.mods when (sp?.world?.mods ?? 0) > 0 =>
                                '${sp!.world!.mods}',
                              ServerTab.history when (gens ?? 0) > 0 => '$gens',
                              _ => null,
                            },
                          ),
                    ],
                    onChanged: (t) => context.go(HubRoutes.server(id, t)),
                  ),
                ],
              ),
              _tabBody(context, sp),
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

  Widget _tabBody(BuildContext context, SpaceSummary? sp) {
    if (sp == null) {
      return MsLoading(
        label: context.s.actions.loading,
        child: const MsStack(gap: 12, children: [MsSkeleton(part: .6, height: 28), MsSkeleton()]),
      );
    }
    return switch (tab) {
      ServerTab.overview => ServerOverviewTab(space: sp),
      ServerTab.players => PlayersTab(space: sp),
      ServerTab.mods => ModsTab(space: sp),
      ServerTab.history => HistoryTab(space: sp),
      ServerTab.admin => ServerAdminTab(space: sp),
    };
  }
}

/// Way back, picture, name, what it runs and lock.
class _Heading extends StatelessWidget {
  const _Heading({required this.id, required this.space, required this.name});

  final String id;
  final SpaceSummary? space;
  final String name;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final sv = s.server;
    final sp = space;
    final usage = ServerDataScope.of(context).details.value?.usage;
    final w = sp?.world;
    final l = sp?.lock;
    final facts = [
      if (sp?.profile == Profile.generic)
        s.world.genericFolder
      else ...[
        if (w?.mcVersion != null) s.world.minecraft(w!.mcVersion),
        if (w?.loader case final lo?)
          // the version of a vanilla server is the one of Minecraft
          s.world.loader(lo.name, lo == Loader.vanilla ? null : w!.loaderVersion),
        if (w != null && w.mods > 0) s.world.mods(w.mods),
      ],
      if (usage != null) sv.onHub(s.fmt.size(usage.logical)),
    ];
    final head = sp?.head;
    return MsStack(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: MsBackButton(label: sv.crumb, onPressed: () => context.go(HubRoutes.overview)),
        ),
        Row(
          spacing: PixelScope.of(context).d(16),
          children: [
            SpaceIcon(id: id),
            Expanded(
              child: MsPageHead(
                title: name,
                text: facts.isEmpty ? null : facts.join(', '),
                actions: [
                  if (head != null)
                    MsButton(
                      label: sv.zipHead(head.n),
                      icon: MsIcons.download,
                      onPressed: () => app.platform.download(
                        app.api.zipUrl(id, n: head.n),
                        filename: '$id-${head.n}.zip',
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (sp != null)
          MsWrap(
            gap: 12,
            children: [
              LockBadge(LockView.of(sp, me: app.me)),
              if (l != null)
                MsText(
                  [
                    l.name,
                    if (!l.stale && l.info.players.isNotEmpty)
                      s.overview.online(l.info.players.length),
                  ].join(', '),
                ),
            ],
          ),
      ],
    );
  }
}
