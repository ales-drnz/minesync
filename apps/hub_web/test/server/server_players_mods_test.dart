// Players and Mods tabs: rows with generated avatar (never a skin), search and
// sorting; mods list with filters and detail (site only http/https
// opened in a new tab, "nessun metadato"), empty states, golden.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_hub_web/src/pages/server/mods/mod_detail.dart';
import 'package:minesync_hub_web/src/pages/server/mods/safe_homepage.dart';
import 'package:minesync_hub_web/src/pages/server/players/players_tab.dart';
import 'package:ms_ui/ms_ui.dart';

import '../support/harness.dart';
import '../support/server_fixtures.dart';
import '../support/server_helpers.dart';

const _tall = Size(1280, 2000);

List<String> _order(WidgetTester t) => [
  for (final c in t.widgetList<PlayerRow>(find.byType(PlayerRow))) playerName(c.player),
];

Finder _row(String title) =>
    find.byWidgetPredicate((w) => w is MsListRow && w.title == title, description: 'riga $title');

void main() {
  setUpAll(loadFonts);

  group('Players', () {
    testWidgets('row: generated avatar, OP, whitelist, statistics', (t) async {
      await pumpHub(t, serverState(), location: '/server/survival/players', size: _tall);
      await settle(t);
      expect(msTextContaining('4 giocatori, 3 online, 2 OP, whitelist attiva'), findsOneWidget);
      expect(find.byType(PlayerRow), findsNWidgets(4));
      // avatars generated from the name: no network image
      expect(find.byType(Image), findsNothing);
      expect(find.byWidgetPredicate((w) => w is MsAvatar && w.name == 'bob'), findsWidgets);
      expect(msText('61 h 12 min'), findsOneWidget);
      expect(msText('1.842'), findsWidgets);
      expect(msText('412 km'), findsWidgets);
      expect(msText('800 m'), findsWidgets);
      expect(msTextContaining('in gioco ora'), findsNWidgets(3));
      expect(msTextContaining('host'), findsOneWidget);
      expect(msTextContaining('fuori whitelist'), findsOneWidget);
    });

    testWidgets('search and sorting', (t) async {
      await pumpHub(t, serverState(), location: '/server/survival/players', size: _tall);
      await settle(t);
      expect(msText('Ordina per'), findsOneWidget);
      expect(_order(t), ['bob', 'carol', 'alice', 'dave']);
      await tapOn(t, find.bySemanticsLabel('Morti').first);
      expect(_order(t), ['carol', 'bob', 'alice', 'dave']);
      await t.enterText(find.byType(EditableText).first, 'CAR');
      await settle(t);
      expect(_order(t), ['carol']);
      await t.enterText(find.byType(EditableText).first, 'zzz');
      await settle(t);
      expect(msText('Nessun risultato con questi filtri.'), findsOneWidget);
    });

    testWidgets('no players: empty state', (t) async {
      await pumpHub(t, serverState(me: bob), location: '/server/creativo/players');
      await settle(t);
      expect(msText('Nessun giocatore'), findsOneWidget);
    });

    testWidgets('hub error: notice with Riprova', (t) async {
      final s = serverState(setup: (a) => a.playerLists.remove('survival'));
      await pumpHub(t, s, location: '/server/survival/players');
      await settle(t);
      expect(msText('Non trovato: potrebbe essere stato eliminato'), findsOneWidget);
      fakeApi(s).playerLists['survival'] = samplePlayers();
      await tapOn(t, msButton('Riprova'));
      expect(find.byType(PlayerRow), findsNWidgets(4));
    });

    testWidgets('golden: Players', (t) async {
      await expectHubGolden(
        t,
        'server_players',
        serverState(me: bob),
        location: '/server/survival/players',
        size: const Size(1280, 1400),
        prepare: settle,
      );
    });

    testWidgets('golden: Players, empty', (t) async {
      await expectHubGolden(
        t,
        'server_players_empty',
        serverState(me: bob),
        location: '/server/creativo/players',
        size: const Size(1280, 700),
        prepare: settle,
      );
    });
  });

  group('Mods', () {
    test('site: only http and https with a host', () {
      expect(safeHomepage('https://turbo-render.example/')?.host, 'turbo-render.example');
      expect(safeHomepage(' http://a.example/x '), isNotNull);
      expect(safeHomepage('javascript:alert(1)'), isNull);
      expect(safeHomepage('file:///etc/passwd'), isNull);
      expect(safeHomepage('https://'), isNull);
      expect(safeHomepage(null), isNull);
    });

    testWidgets('summary, list, detail with the site opened in a new tab', (t) async {
      final s = serverState(me: bob);
      await pumpHub(t, s, location: '/server/survival/mods', size: _tall);
      await settle(t);
      expect(find.bySemanticsLabel(RegExp('318 MB')), findsWidgets);
      expect(find.byType(MsListRow), findsNWidgets(4));
      // the first by name is selected
      expect(msText('Biomi Lontani'), findsNWidgets(2));
      await tapOn(t, _row('Turbo Render'));
      expect(msText('studio-pixel, ninfea'), findsOneWidget);
      expect(msText('LGPL-3.0'), findsOneWidget);
      expect(msText('#12, aggiornata in #33'), findsOneWidget);
      await tapOn(t, msButtonSem('Apri turbo-render.example in una nuova scheda'));
      expect(fakePlatform(s).opened.single.toString(), 'https://turbo-render.example/');
    });

    testWidgets('jar without metadata and closing the detail', (t) async {
      await pumpHub(t, serverState(), location: '/server/survival/mods', size: _tall);
      await settle(t);
      await tapOn(t, _row('server-tweak-local'));
      expect(msText('Nessun metadato'), findsOneWidget);
      expect(msText('mods/server-tweak-local.jar'), findsOneWidget);
      expect(msText('9f2c…41ab'), findsOneWidget);
      await tapOn(t, msButtonSem('Chiudi il dettaglio'));
      expect(find.byType(ModDetail), findsNothing);
    });

    testWidgets('search by author, filters, sorting by size', (t) async {
      await pumpHub(t, serverState(), location: '/server/survival/mods', size: _tall);
      await settle(t);
      await t.enterText(find.byType(EditableText).first, 'ninfea');
      await settle(t);
      expect(find.byType(MsListRow), findsOneWidget);
      expect(msText('1 di 4'), findsOneWidget);
      await t.enterText(find.byType(EditableText).first, '');
      await settle(t);
      // segmented filters, as in the app
      Finder segment(String label) => find.bySemanticsLabel('$label (1)');
      await tapOn(t, segment('Senza metadati'));
      expect(find.byType(MsListRow), findsOneWidget);
      await tapOn(t, segment('Cambiate in #41'));
      expect(t.widget<MsListRow>(find.byType(MsListRow)).title, 'Forziere Plus');
    });

    testWidgets('phone: the detail takes the place of the list and gives it back', (t) async {
      await pumpHub(
        t,
        serverState(),
        location: '/server/survival/mods',
        size: const Size(390, 844),
      );
      await settle(t);
      expect(find.byType(ModDetail), findsNothing);
      await tapOn(t, _row('Turbo Render'));
      expect(find.byType(ModDetail), findsOneWidget);
      expect(_row('Biomi Lontani'), findsNothing);
      await tapOn(t, msButton('Installate'));
      expect(find.byType(ModDetail), findsNothing);
      expect(_row('Biomi Lontani'), findsOneWidget);
    });

    testWidgets('no mods: empty state', (t) async {
      await pumpHub(t, serverState(), location: '/server/creativo/mods');
      await settle(t);
      expect(msText('Server vanilla'), findsOneWidget);
    });

    testWidgets('golden: Mods with detail', (t) async {
      await expectHubGolden(
        t,
        'server_mods',
        serverState(),
        location: '/server/survival/mods',
        size: const Size(1280, 1000),
        prepare: (t) async {
          await settle(t);
          await t.tap(_row('Turbo Render'));
          await settle(t);
        },
      );
    });

    testWidgets('golden: Mods, empty', (t) async {
      await expectHubGolden(
        t,
        'server_mods_empty',
        serverState(),
        location: '/server/creativo/mods',
        size: const Size(1280, 700),
        prepare: settle,
      );
    });
  });
}
