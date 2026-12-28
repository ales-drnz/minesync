// Sidebar: home, the servers with their state, settings.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../screens/common.dart';
import '../state/app_state.dart';

/// Icon of a server in the sidebar: its `server-icon.png` if there is one,
/// otherwise the generic server icon.
class ServerNavIcon extends StatelessWidget {
  const ServerNavIcon({super.key, required this.url});
  final Uri? url;

  @override
  Widget build(BuildContext context) {
    const fallback = MsIcon(MsIcons.server);
    final u = url;
    if (u == null) return fallback;
    // fills the space of the entry icon (24 px in the sidebar)
    final side = IconTheme.of(context).size ?? PixelScope.of(context).d(16);
    return Image.network(
      u.toString(),
      width: side,
      height: side,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.none,
      isAntiAlias: false,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

/// Sidebar: Home, the hub's servers with the lock state, the settings.
class AppSidebar extends StatelessWidget {
  const AppSidebar({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.shell;
    final route = app.route;
    final g = PixelScope.of(context);
    return MsSidebar(
      children: [
        MsNavItem(
          label: s.home,
          icon: const MsIcon(MsIcons.home),
          current: route is HomeRoute,
          onPressed: () => app.go(const HomeRoute()),
        ),
        MsSidebarSection(s.servers),
        for (final sp in app.spaces)
          MsNavItem(
            label: sp.name,
            icon: ServerNavIcon(url: serverIconUrl(app, sp.id, sp.head?.n)),
            iconSize: 24,
            current: switch (route) {
              ServerRoute(:final space) ||
              SessionRoute(:final space) ||
              HistoryRoute(:final space) ||
              ModpackRoute(:final space) => space == sp.id,
              _ => false,
            },
            trailing: MsNavTrail(dot: _dot(sp.lock)),
            // the state not only by the dot's color
            semanticLabel:
                '${sp.name}, ${switch (lockViewOf(sp, app.me)) {
                  LockView.free => context.s.lock.free,
                  LockView.stale => context.s.lock.stale,
                  LockView.saving => context.s.lock.saving,
                  LockView.play || LockView.mine => context.s.lock.playing,
                }}',
            onPressed: () => app.go(ServerRoute(sp.id)),
          ),
        if (app.spaces.isEmpty && app.connection == Connection.online)
          Padding(
            padding: EdgeInsets.fromLTRB(g.d(8), g.d(4), g.d(8), g.d(8)),
            child: MsText.small(context.s.home.noServers, tone: MsTextTone.secondary),
          ),
        // dashed slot aligned with the items (same column as the icon);
        // Ctrl+N works but is not shown
        if (app.me?.admin ?? false)
          MsNavItem(
            label: s.newServer,
            icon: const MsIcon(MsIcons.plus),
            dashed: true,
            current: route is NewServerRoute,
            semanticLabel: s.newServer,
            onPressed: () => app.go(const NewServerRoute()),
          ),
        const Spacer(),
        if (app.prefetching case final id?) _Prefetch(space: id),
      ],
      // Settings at the bottom, under a thin line: a utility item, not a place
      // like the servers
      footer: [
        MsNavItem(
          label: s.settings,
          icon: const MsIcon(MsIcons.gear),
          current: route is SettingsRoute,
          onPressed: () => app.go(const SettingsRoute()),
        ),
      ],
    );
  }

  static MsNavDotKind _dot(LockHolder? l) => l == null
      ? MsNavDotKind.free
      : l.stale
      ? MsNavDotKind.stale
      : MsNavDotKind.play;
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
        return MsSlot(
          padding: const EdgeInsets.all(12),
          child: MsStack(
            gap: 8,
            children: [
              MsText.label(strings.shell.background, tone: MsTextTone.secondary),
              MsProgressMeta(
                start: MsText.rich([
                  MsSpan('${s.prefetchWord} '),
                  MsSpan(name, strong: true),
                ], kind: MsTextKind.small),
                end: MsText.small(strings.fmt.percent(frac), weight: 700, tabular: true),
              ),
              MsProgress(
                value: frac,
                thin: true,
                semanticLabel: strings.shell.prefetching(name, (frac * 100).floor()),
              ),
              MsText.small(s.prefetchHint, tone: MsTextTone.secondary),
            ],
          ),
        );
      },
    );
  }
}
