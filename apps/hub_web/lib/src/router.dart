// Web UI paths with real URLs (the hub serves index.html for every path without
// an extension): the browser back button and direct links work. For a new page:
// a constant or a constructor in [HubRoutes], a GoRoute below, the page wrapped
// in PageTitle.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'pages/admin/admin_page.dart';
import 'pages/download/download_page.dart';
import 'pages/not_found_page.dart';
import 'pages/overview/overview_page.dart';
import 'pages/server/server_page.dart';
import 'shell/shell.dart';
import 'state/hub_state.dart';

/// Tabs of a server page, with their URL piece.
enum ServerTab {
  overview(''),
  players('players'),
  mods('mods'),
  history('history'),
  admin('admin');

  const ServerTab(this.slug);
  final String slug;

  static ServerTab? fromSlug(String? s) =>
      s == null || s.isEmpty ? overview : values.where((t) => t.slug == s).firstOrNull;
}

/// Sections of the Admin area (`/admin/<slug>`), in design order.
enum AdminSection {
  general('general'),
  members('members'),
  history('history'),
  sessions('sessions'),
  protection('protection'),
  exclusions('exclusions'),
  telegram('telegram'),
  stats('stats'),
  system('system');

  const AdminSection(this.slug);
  final String slug;

  static AdminSection? fromSlug(String? s) => values.where((t) => t.slug == s).firstOrNull;
}

/// The page URLs.
abstract final class HubRoutes {
  static const overview = '/';
  static const download = '/dl';
  static const admin = '/admin';

  static String server(String id, [ServerTab tab = ServerTab.overview]) => tab == ServerTab.overview
      ? '/server/${Uri.encodeComponent(id)}'
      : '/server/${Uri.encodeComponent(id)}/${tab.slug}';

  /// The mod [file] open in the Mods tab.
  static String mod(String id, String file) =>
      '${server(id, ServerTab.mods)}?mod=${Uri.encodeQueryComponent(file)}';

  /// The version [n] open in the History tab.
  static String version(String id, int n) => '${server(id, ServerTab.history)}?n=$n';

  static String adminSection(AdminSection s) => '/admin/${s.slug}';
}

/// Always the same page (same key) with the URL's content: the navigator never
/// swaps two routes, so when the section changes the old page does not stay
/// drawn for a frame over the new one (pages are transparent over the shell
/// background). The content restarts from zero when the page family
/// ([pageFamily]) changes.
Page<void> _page(GoRouterState s, Widget child) => NoTransitionPage<void>(
  key: const ValueKey('hub-page'),
  child: KeyedSubtree(key: ValueKey(pageFamily(s.uri)), child: child),
);

/// A page's "family": Admin, a server, Download… Changing the Admin section or
/// a server tab updates the same page instead of recreating it: recreating it
/// reloaded the data and the Admin head changed height at every click.
String pageFamily(Uri u) {
  final seg = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (seg.isEmpty) return '/';
  if (seg[0] == 'server' && seg.length > 1) return '/server/${seg[1]}';
  return '/${seg[0]}';
}

/// The web UI router; [initialLocation] is for tests.
GoRouter buildRouter({String? initialLocation}) {
  late final GoRouter router;
  // from a section to another nothing is lost
  FutureOr<bool> leaveAdmin(BuildContext context, GoRouterState _) {
    final to = router.routeInformationProvider.value.uri;
    if (pageFamily(to) == HubRoutes.admin) return true;
    return HubStateScope.read(context).askBeforeLeaving?.call() ?? true;
  }

  router = _router(initialLocation, leaveAdmin);
  // a dialog belongs to the address it was opened on: the Back of the browser
  // changes only what is under it
  final delegate = router.routerDelegate;
  var shown = delegate.currentConfiguration.uri;
  delegate.addListener(() {
    final now = delegate.currentConfiguration.uri;
    if (now == shown) return;
    shown = now;
    delegate.navigatorKey.currentState?.popUntil((r) => r is! PopupRoute);
  });
  return router;
}

GoRouter _router(String? initialLocation, ExitCallback leaveAdmin) => GoRouter(
  initialLocation: initialLocation,
  // outside the shell, in the main navigator: its own key
  errorPageBuilder: (context, s) => NoTransitionPage<void>(
    key: s.pageKey,
    child: HubShell(location: s.uri.path, child: const NotFoundPage()),
  ),
  routes: [
    ShellRoute(
      builder: (context, s, child) => HubShell(location: s.uri.path, child: child),
      routes: [
        GoRoute(path: HubRoutes.overview, pageBuilder: (c, s) => _page(s, const OverviewPage())),
        GoRoute(path: HubRoutes.download, pageBuilder: (c, s) => _page(s, const DownloadPage())),
        // tabs and sections at the same level, not nested: a single page on the
        // stack, never the Overview under a tab
        GoRoute(
          path: '/server/:id',
          pageBuilder: (c, s) => _page(s, ServerPage(id: s.pathParameters['id']!)),
        ),
        GoRoute(
          path: '/server/:id/:tab',
          pageBuilder: (c, s) {
            final tab = ServerTab.fromSlug(s.pathParameters['tab']);
            return _page(
              s,
              tab == null
                  ? const NotFoundPage()
                  : ServerPage(
                      id: s.pathParameters['id']!,
                      tab: tab,
                      mod: s.uri.queryParameters['mod'],
                      version: int.tryParse(s.uri.queryParameters['n'] ?? ''),
                    ),
            );
          },
        ),
        GoRoute(
          path: HubRoutes.admin,
          onExit: leaveAdmin,
          pageBuilder: (c, s) => _page(s, const AdminPage()),
        ),
        GoRoute(
          path: '/admin/:section',
          onExit: leaveAdmin,
          pageBuilder: (c, s) {
            final sec = AdminSection.fromSlug(s.pathParameters['section']);
            return _page(s, sec == null ? const NotFoundPage() : AdminPage(section: sec));
          },
        ),
      ],
    ),
  ],
);
