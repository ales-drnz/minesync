// Sidebar: home, the servers with their state, settings.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show LockIcon, LockView;

import '../l10n/l10n.dart';
import '../screens/common.dart';
import '../screens/home/home_server.dart';
import '../state/app_state.dart';

/// Sidebar: Home, the hub's servers with the lock state, the settings.
class AppSidebar extends StatelessWidget {
  const AppSidebar({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.shell;
    final route = app.route;
    final g = PixelScope.of(context);
    final prefetch = switch (app.prefetching) {
      null => null,
      final id => _Prefetch(space: id),
    };
    // a large interface on a small screen: the servers need the height
    final short = MsTheme.phoneOf(context);
    // room for the focus shapes in the part that scrolls
    final side = EdgeInsets.symmetric(horizontal: g.d(4));
    final width = g.d(MsTheme.stackOf(context) ? MsWidths.sidebarNarrow : MsWidths.sidebar);
    return SizedBox(
      // wider with large text, while the page keeps most of the window
      width: MediaQuery.textScalerOf(
        context,
      ).scale(width).clamp(width, math.max(width, MediaQuery.sizeOf(context).width * .32)),
      child: Padding(
        padding: EdgeInsets.fromLTRB(g.d(4), 0, g.d(4), g.d(8)),
        child: MsNavColumn(
          semanticLabel: s.navigation,
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(g.d(4)),
                child: FocusTraversalGroup(
                  child: MsStack(
                    gap: 4,
                    children: [
                      MsNavItem(
                        label: s.home,
                        icon: MsIcons.home,
                        current: route is HomeRoute,
                        onPressed: () => app.go(const HomeRoute()),
                      ),
                      MsNavHeading(s.servers),
                      for (final sp in app.spaces) _server(context, app, sp),
                      if (app.spaces.isEmpty && app.connection == Connection.online)
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: g.d(12), vertical: g.d(4)),
                          child: MsText(
                            context.s.home.noServers,
                            role: MsTextRole.bodyS,
                            tone: MsTextTone.secondary,
                          ),
                        ),
                      if (app.me?.admin ?? false)
                        MsNavItem(
                          label: s.newServer,
                          icon: MsIcons.plus,
                          current: route is NewServerRoute,
                          onPressed: () => app.go(const NewServerRoute()),
                        ),
                      if (short) ?prefetch,
                    ],
                  ),
                ),
              ),
            ),
            if (!short) ?prefetch,
            Padding(
              padding: side,
              child: MsNavItem(
                label: s.settings,
                icon: MsIcons.gear,
                current: route is SettingsRoute,
                onPressed: () => app.go(const SettingsRoute()),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _server(BuildContext context, AppState app, SpaceSummary sp) {
    final view = LockView.of(sp, me: app.me);
    final current = switch (app.route) {
      ServerRoute(:final space) ||
      SessionRoute(:final space) ||
      HistoryRoute(:final space) ||
      ModpackRoute(:final space) => space == sp.id,
      _ => false,
    };
    return MsNavItem(
      label: sp.name,
      subtitle: view.line(context.s, sp, me: app.me),
      leading: MsTile(id: sp.id, cell: 4, image: serverIcon(app, sp)),
      trailing: LockIcon(view, current: current),
      current: current,
      onPressed: () => app.go(ServerRoute(sp.id)),
    );
  }
}

/// Background prefetch at the bottom of the sidebar.
class _Prefetch extends StatelessWidget {
  const _Prefetch({required this.space});
  final String space;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final ss = app.spaceState(space);
    return ListenableBuilder(
      listenable: ss,
      builder: (context, _) {
        final progress = prefetchProgress(ss);
        if (progress == null) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: PixelScope.of(context).d(16),
            vertical: PixelScope.of(context).d(12),
          ),
          child: MsStack(
            gap: 8,
            children: [
              MsProgress(value: progress, label: strings.shell.background),
              MsText(
                strings.home.prefetching(app.space(space)?.name ?? space),
                role: MsTextRole.bodyS,
                tone: MsTextTone.secondary,
              ),
            ],
          ),
        );
      },
    );
  }
}
