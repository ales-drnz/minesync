// Sidebar: home, the servers with their state, settings.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show LockIcon, LockView;

import '../l10n/l10n.dart';
import '../screens/common.dart';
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
    // room for the focus shapes in the part that scrolls
    final side = EdgeInsets.symmetric(horizontal: g.d(4));
    return SizedBox(
      width: g.d(MsTheme.stackOf(context) ? MsWidths.sidebarNarrow : MsWidths.sidebar),
      child: Padding(
        padding: EdgeInsets.fromLTRB(g.d(4), 0, g.d(4), g.d(8)),
        child: MsNavColumn(
          semanticLabel: s.navigation,
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(g.d(4)),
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
                  ],
                ),
              ),
            ),
            if (app.prefetching case final id?) _Prefetch(space: id),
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
    final state = view.label(context.s);
    final current = switch (app.route) {
      ServerRoute(:final space) ||
      SessionRoute(:final space) ||
      HistoryRoute(:final space) ||
      ModpackRoute(:final space) => space == sp.id,
      _ => false,
    };
    return MsNavItem(
      label: sp.name,
      subtitle: state,
      leading: MsTile(id: sp.id, cell: 4, image: serverIcon(app, sp)),
      trailing: LockIcon(view, current: current),
      current: current,
      semanticLabel: '${sp.name}, $state',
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
    final s = strings.home;
    final ss = app.spaceState(space);
    return ListenableBuilder(
      listenable: ss,
      builder: (context, _) {
        final t = ss.transfer;
        // only while it is really downloading: in the initial scan and in the
        // closing after the last byte there is no fraction and the box used to
        // show 0% before disappearing; at 100% it disappears at once, like the
        // bar on the server page
        if (t == null || t.phase != 'download' || t.total <= 0 || t.done >= t.total) {
          return const SizedBox.shrink();
        }
        final frac = t.fraction ?? 0;
        final name = app.space(space)?.name ?? space;
        return Padding(
          padding: EdgeInsets.all(PixelScope.of(context).d(12)),
          child: MsStack(
            gap: 8,
            children: [
              MsProgress(
                value: frac,
                label: strings.shell.background,
                semanticLabel: strings.shell.prefetching(name, (frac * 100).floor()),
              ),
              MsText.rich([
                MsSpan('${s.prefetchWord} '),
                MsSpan(name, strong: true),
              ], role: MsTextRole.bodyS),
              MsText(s.prefetchHint, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
            ],
          ),
        );
      },
    );
  }
}
