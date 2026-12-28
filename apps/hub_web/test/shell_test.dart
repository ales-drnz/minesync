// Frame and paths: header tabs (Admin only for admins), real URLs with browser
// tab titles, back, server and admin stub pages, page not found, access denied,
// language and theme from the header, frame golden.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:minesync_hub_web/src/pages/admin/admin_page.dart';
import 'package:minesync_hub_web/src/pages/download/download_page.dart';
import 'package:minesync_hub_web/src/pages/not_found_page.dart';
import 'package:minesync_hub_web/src/pages/overview/overview_page.dart';
import 'package:minesync_hub_web/src/pages/server/server_page.dart';
import 'package:minesync_hub_web/src/router.dart';
import 'package:minesync_hub_web/src/shell/access_denied.dart';
import 'package:minesync_hub_web/src/shell/header.dart';
import 'package:minesync_hub_web/src/state/hub_state.dart';
import 'package:ms_l10n/ms_l10n.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show OfflineNotice;

import 'support/harness.dart';

GoRouter routerOf(WidgetTester t) => GoRouter.of(t.element(find.byType(HubHeader)));

void main() {
  setUpAll(loadFonts);

  test('page URLs', () {
    expect(HubRoutes.server('survival'), '/server/survival');
    expect(HubRoutes.server('survival', ServerTab.mods), '/server/survival/mods');
    expect(HubRoutes.adminSection(AdminSection.telegram), '/admin/telegram');
    expect(ServerTab.fromSlug(null), ServerTab.overview);
    expect(ServerTab.fromSlug('history'), ServerTab.history);
    expect(ServerTab.fromSlug('nope'), isNull);
    expect(navFor('/server/x/mods'), HubNav.servers);
    expect(navFor('/dl'), HubNav.download);
    expect(navFor('/admin/system'), HubNav.admin);
  });

  testWidgets('header tabs and page titles; back', (t) async {
    await pumpHub(t, testState());
    expect(find.byType(OverviewPage), findsOneWidget);
    expect(documentTitle(t), 'Server (Homelab)');
    await t.tap(find.bySemanticsLabel('Download'));
    await settle(t);
    expect(find.byType(DownloadPage), findsOneWidget);
    expect(documentTitle(t), 'Download (Homelab)');
    await t.tap(find.bySemanticsLabel('Admin').first);
    await settle(t);
    expect(find.byType(AdminPage), findsOneWidget);
    expect(documentTitle(t), 'Amministrazione (Homelab)');
    // navigating by URL (the browser back button changes the URL)
    // changing section updates the same page: no data reloaded and no head
    // changing height at every click
    final area = find.byWidgetPredicate((w) => '${w.runtimeType}' == '_AdminArea');
    final page = t.state(area);
    routerOf(t).go(HubRoutes.adminSection(AdminSection.telegram));
    await settle(t);
    expect(documentTitle(t), 'Telegram (Homelab)');
    expect(t.state(area), same(page));
    // the search above the sections, as in the app settings
    final sidebar = t.getRect(find.byType(MsSectionedPage<AdminSection?>));
    final search = t.getRect(find.byType(MsTextInput).first);
    expect(sidebar.contains(search.center), isTrue);
    expect(search.top, lessThan(t.getRect(find.byType(MsNavItem).first).top));
    routerOf(t).go(HubRoutes.admin);
    await settle(t);
    expect(documentTitle(t), 'Amministrazione (Homelab)');
  });

  testWidgets('member: no Admin tab, /admin says "riservata agli admin"', (t) async {
    await pumpHub(t, testState(me: bob), location: '/admin/members');
    expect(find.bySemanticsLabel('Admin'), findsNothing);
    expect(find.byType(AdminOnly), findsOneWidget);
    expect(msText('Area riservata agli admin'), findsWidgets);
  });

  testWidgets('server page: tabs with URL, Administration admin only', (t) async {
    await pumpHub(t, testState(), location: '/server/survival/history');
    expect(
      find.byWidgetPredicate((w) => w is ServerPage && w.tab == ServerTab.history),
      findsOneWidget,
    );
    // a single page on the stack (no Overview under the tab): when the tab
    // changes the old one does not stay drawn
    expect(find.byType(ServerPage, skipOffstage: false), findsOneWidget);
    expect(documentTitle(t), 'Survival: Storia (Homelab)');
    await t.tap(find.bySemanticsLabel(RegExp(r'^Mod\b')).first);
    await settle(t);
    expect(
      find.byWidgetPredicate((w) => w is ServerPage && w.tab == ServerTab.mods),
      findsOneWidget,
    );
    expect(find.byType(ServerPage, skipOffstage: false), findsOneWidget);
    expect(routerOf(t).routerDelegate.currentConfiguration.uri.path, '/server/survival/mods');
  });

  testWidgets('member: no server Administration tab', (t) async {
    await pumpHub(t, testState(me: bob), location: '/server/survival/admin');
    expect(find.byType(NotFoundPage), findsOneWidget);
  });

  testWidgets('unknown path or server: page not found', (t) async {
    await pumpHub(t, testState(), location: '/nope/really');
    expect(find.byType(NotFoundPage), findsOneWidget);
    await t.tap(msButton('Torna ai server'));
    await settle(t);
    expect(find.byType(OverviewPage), findsOneWidget);
    routerOf(t).go('/server/sconosciuto');
    await settle(t);
    expect(find.byType(NotFoundPage), findsOneWidget);
  });

  testWidgets('access denied on every path, Riprova and ZeroTier link', (t) async {
    final s = testState(
      setup: (s) => s.debugSet(
        connection: HubConnection.denied,
        lastError: const ApiError(
          ErrorCode.unauthenticated,
          'x',
          details: {'ip': '198.51.100.23', 'network': '192.0.2.0/24'},
        ),
      ),
    );
    await pumpHub(t, s, location: '/dl');
    expect(find.byType(AccessDeniedPage), findsOneWidget);
    expect(find.byType(DownloadPage), findsNothing);
    expect(msText('Dispositivo non riconosciuto'), findsWidgets);
    expect(find.bySemanticsLabel('Download'), findsNothing);
    await t.tap(msButton('Cos\'è ZeroTier?'));
    expect(fakePlatform(s).opened, [zeroTierInfo]);
    fakeApi(s).calls.clear();
    await t.tap(msButton('Riprova'));
    await t.pump();
    expect(fakeApi(s).calls, contains('hub'));
    expect(s.connection, HubConnection.online);
    s.debugStop();
  });

  testWidgets('IT/EN and theme from the header', (t) async {
    final s = testState();
    await pumpHub(t, s);
    await t.tap(find.bySemanticsLabel('English'));
    await t.pump();
    expect(s.lang, Lang.en);
    expect(fakePlatform(s).prefs[PrefKeys.lang], 'en');
    expect(find.bySemanticsLabel('Servers'), findsWidgets);
    expect(documentTitle(t), 'Servers (Homelab)');
    final light = MsTheme.of(t.element(find.byType(OverviewPage))).brightness == Brightness.light;
    await t.tap(find.bySemanticsLabel(light ? 'Switch to dark theme' : 'Switch to light theme'));
    await t.pump();
    expect(s.themeChoice, light ? ThemeChoice.dark : ThemeChoice.light);
  });

  testWidgets('pill: live with latency, offline, connecting', (t) async {
    final s = testState();
    await pumpHub(t, s);
    expect(find.byWidgetPredicate((w) => w is MsConnection && w.label == '18 ms'), findsOneWidget);
    s.debugSet(connection: HubConnection.offline);
    await t.pump();
    expect(
      find.byWidgetPredicate(
        (w) => w is MsConnection && w.label == 'Hub non raggiungibile' && !w.online,
      ),
      findsOneWidget,
    );
    expect(find.byType(OfflineNotice), findsOneWidget);
  });

  testWidgets('phone: the connection is an icon that says how it is', (t) async {
    final s = testState();
    await pumpHub(t, s, size: const Size(390, 844));
    expect(t.widget<MsConnection>(find.byType(MsConnection)).compact, isTrue);
    expect(msText('18 ms'), findsNothing);
    expect(find.bySemanticsLabel('18 ms'), findsOneWidget);
    s.debugSet(connection: HubConnection.offline);
    await t.pump();
    expect(find.bySemanticsLabel('18 ms'), findsNothing);
    final header = find.byType(HubHeader);
    expect(
      find.descendant(of: header, matching: find.bySemanticsLabel('Hub non raggiungibile')),
      findsOneWidget,
    );
  });

  testWidgets('text at 200 %: every place stays in the header', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await pumpHub(t, testState(), size: const Size(1440, 900));
    final tabs = t.getRect(find.byType(MsTabs<HubNav>));
    final admin = find.descendant(of: find.byType(HubHeader), matching: msText('Admin'));
    expect(t.getRect(admin).right, lessThan(tabs.right));
  });

  testWidgets('golden: access denied', (t) async {
    final s = testState(
      setup: (s) => s.debugSet(
        connection: HubConnection.denied,
        lastError: const ApiError(ErrorCode.unauthenticated, 'x'),
      ),
    );
    await expectHubGolden(t, 'access_denied', s);
  });

  testWidgets('golden: access denied, phone', (t) async {
    final s = testState(
      setup: (s) => s.debugSet(
        connection: HubConnection.denied,
        lastError: const ApiError(ErrorCode.unauthenticated, 'x'),
      ),
    );
    await expectHubGolden(t, 'access_denied_phone', s, size: const Size(375, 1100));
  });

  testWidgets('golden: frame with server page, dark theme', (t) async {
    final s = testState(setup: (s) => s.setTheme(ThemeChoice.dark));
    await expectHubGolden(
      t,
      'shell_server',
      s,
      location: '/server/survival',
      size: const Size(1280, 600),
    );
  });

  testWidgets('golden: frame at 600 px (navigation at the bottom)', (t) async {
    await expectHubGolden(
      t,
      'shell_narrow',
      testState(),
      location: '/admin',
      size: const Size(600, 700),
    );
  });
}
