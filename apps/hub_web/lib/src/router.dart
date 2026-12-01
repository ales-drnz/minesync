// Percorsi della web UI con URL veri (l'hub serve index.html per ogni
// percorso senza estensione): il tasto indietro del browser e i link
// diretti funzionano. Per una pagina nuova: una costante o un costruttore in
// [HubRoutes], una GoRoute sotto, la pagina avvolta in PageTitle.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'pages/admin/admin_page.dart';
import 'pages/download/download_page.dart';
import 'pages/not_found_page.dart';
import 'pages/overview/overview_page.dart';
import 'pages/server/server_page.dart';
import 'shell/shell.dart';

/// Schede della pagina di un server, con il loro pezzo di URL.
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

/// Sezioni dell'area Admin (`/admin/<slug>`), nell'ordine del design.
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

/// Gli URL delle pagine.
abstract final class HubRoutes {
  static const overview = '/';
  static const download = '/dl';
  static const admin = '/admin';

  static String server(String id, [ServerTab tab = ServerTab.overview]) => tab == ServerTab.overview
      ? '/server/${Uri.encodeComponent(id)}'
      : '/server/${Uri.encodeComponent(id)}/${tab.slug}';

  static String adminSection(AdminSection s) => '/admin/${s.slug}';
}

/// Sempre la stessa pagina (stessa chiave) con il contenuto dell'URL: il
/// navigatore non scambia mai due route, così al cambio di sezione non resta
/// per un frame la pagina vecchia disegnata sopra quella nuova (le pagine
/// sono trasparenti sullo sfondo della shell). Il contenuto riparte da zero
/// quando cambia la famiglia della pagina ([pageFamily]).
Page<void> _page(GoRouterState s, Widget child) => NoTransitionPage<void>(
  key: const ValueKey('hub-page'),
  child: KeyedSubtree(key: ValueKey(pageFamily(s.uri)), child: child),
);

/// La «famiglia» di una pagina: Admin, un server, il Download… Cambiare
/// sezione dell'Admin o scheda di un server aggiorna la stessa pagina invece
/// di ricrearla: ricrearla ricaricava i dati e la testa dell'Admin cambiava
/// altezza a ogni clic.
String pageFamily(Uri u) {
  final seg = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (seg.isEmpty) return '/';
  if (seg[0] == 'server' && seg.length > 1) return '/server/${seg[1]}';
  return '/${seg[0]}';
}

/// Il router della web UI; [initialLocation] serve ai test.
GoRouter buildRouter({String? initialLocation}) => GoRouter(
  initialLocation: initialLocation,
  // fuori dalla shell, nel navigatore principale: chiave sua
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
        // schede e sezioni allo stesso livello, non annidate: una sola pagina
        // nella pila, mai la Panoramica sotto una scheda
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
                  : ServerPage(id: s.pathParameters['id']!, tab: tab),
            );
          },
        ),
        GoRoute(path: HubRoutes.admin, pageBuilder: (c, s) => _page(s, const AdminPage())),
        GoRoute(
          path: '/admin/:section',
          pageBuilder: (c, s) {
            final sec = AdminSection.fromSlug(s.pathParameters['section']);
            return _page(s, sec == null ? const NotFoundPage() : AdminPage(section: sec));
          },
        ),
      ],
    ),
  ],
);
