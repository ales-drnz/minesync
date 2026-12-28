// Overview: summary, cards per lock state, Activity feed with filters and
// previous pages, «New server» only for admins, golden.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_hub_web/src/pages/overview/new_server_dialog.dart';
import 'package:minesync_hub_web/src/pages/server/server_page.dart';
import 'package:minesync_hub_web/src/state/hub_state.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support/harness.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('summary: servers, open now, players now, disk', (t) async {
    await pumpHub(t, testState());
    expect(find.bySemanticsLabel(RegExp(r'^3\s+Server')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^1\s+Aperti ora')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^3\s+Giocatori ora')), findsOneWidget);
    expect(msText('bob, carol e alice'), findsWidgets);
    expect(msText('liberi 1,2 TB su 2,0 TB'), findsOneWidget);
  });

  testWidgets('card: in play with duration, free with last save, stale', (t) async {
    await pumpHub(t, testState());
    expect(msText('Survival'), findsWidgets);
    expect(msText('#41'), findsNothing);
    expect(msTextContaining('42 mod'), findsOneWidget);
    expect(msText('3 online'), findsOneWidget);
    // opened at 16:46, it is now 18:00
    expect(msTextContaining('1 h 14 min, ultimo salvataggio 4 min fa'), findsOneWidget);
    expect(msTextContaining('Ultimo salvataggio'), findsOneWidget);
    expect(msTextContaining('ieri 22:47'), findsOneWidget);
    expect(msTextContaining('31 GB'), findsOneWidget);
    expect(msTextContaining('Nessun segnale dal PC di carol da 3 min'), findsOneWidget);
    expect(msTextContaining('NeoForge'), findsOneWidget);
    expect(msTextContaining('214 mod'), findsOneWidget);
  });

  testWidgets('the card leads to the server page', (t) async {
    await pumpHub(t, testState());
    await t.tap(find.byWidgetPredicate((w) => w is MsSlab && w.semanticLabel == 'Apri Creativo'));
    await settle(t);
    expect(find.byWidgetPredicate((w) => w is ServerPage && w.id == 'creativo'), findsOneWidget);
    expect(documentTitle(t), 'Creativo: Panoramica (Homelab)');
  });

  testWidgets('activity: word per type, sentences, filters', (t) async {
    await pumpHub(t, testState());
    // colors as in the app: normal life neutral, «Not responding» yellow, the
    // restore accent
    Finder word(MsTextTone tone) =>
        find.byWidgetPredicate((w) => w is MsText && w.role == MsTextRole.labelS && w.tone == tone);
    expect(word(MsTextTone.play), findsNothing);
    expect(word(MsTextTone.secondary), findsWidgets);
    expect(word(MsTextTone.stale), findsWidgets);
    expect(word(MsTextTone.accent), findsOneWidget);
    expect(msText('bob ha salvato sull\'hub'), findsOneWidget);
    expect(msTextContaining('salvataggio automatico'), findsOneWidget);
    expect(msText('bob ha ripristinato la versione 37'), findsOneWidget);
    expect(msText('carol ha chiuso il server dopo 2 h 05 min'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Salvataggi'));
    await t.pump();
    expect(msText('carol ha chiuso il server dopo 2 h 05 min'), findsNothing);
    expect(msText('bob ha salvato sull\'hub'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Admin').last);
    await t.pump();
    expect(msTextContaining('ha cambiato le impostazioni: Sessioni di gioco'), findsOneWidget);
  });

  testWidgets('activity: a live event appears at the top', (t) async {
    final s = testState();
    await pumpHub(t, s);
    s.debugSet(
      events: [
        ...s.events.reversed,
        HubEvent(
          seq: 9,
          ts: at(17, 59),
          type: EventType.memberRole,
          actor: 'alice',
          data: const {'memberId': 'b2b2b2b2b2', 'member': 'bob', 'role': 'admin'},
        ),
      ],
    );
    await t.pump();
    expect(msText('alice ha reso admin bob'), findsOneWidget);
  });

  testWidgets('"Mostra le precedenti" asks the hub for the page with before', (t) async {
    final older = [
      for (var i = 1; i <= 30; i++)
        HubEvent(
          seq: i,
          ts: at(10, i),
          type: EventType.push,
          space: 'survival',
          actor: 'p$i',
          data: {'n': i, 'kind': 'push'},
        ),
    ];
    final api = FakeHubApi(events: older);
    final s = testState(
      api: api,
      setup: (s) => s.debugSet(events: older.sublist(20), eventsMore: true),
    );
    await pumpHub(t, s, size: const Size(1280, 1600));
    expect(msText('p30 ha salvato sull\'hub'), findsOneWidget);
    expect(msText('p22 ha salvato sull\'hub'), findsNothing);
    await t.tap(find.bySemanticsLabel('Mostra le precedenti'));
    await t.pump();
    expect(msText('p22 ha salvato sull\'hub'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Mostra le precedenti'));
    await t.pump();
    await t.pump();
    expect(api.calls, contains('events after=null before=21'));
    expect(s.events.length, 30);
  });

  testWidgets('admin: "Nuovo server" creates and leads to the server page', (t) async {
    final s = testState();
    await pumpHub(t, s);
    await t.tap(find.bySemanticsLabel('Nuovo server').first);
    await settle(t);
    expect(find.byType(NewServerDialog), findsOneWidget);
    await t.enterText(find.byType(EditableText), 'Pianura Nuova');
    await t.pump();
    expect(msText('13/40'), findsOneWidget);
    await t.tap(msButton('Crea'));
    await settle(t);
    expect(fakeApi(s).calls, contains('createSpace Pianura Nuova'));
    expect(
      find.byWidgetPredicate((w) => w is ServerPage && w.id == 'pianura-nuova'),
      findsOneWidget,
    );
  });

  testWidgets('member: no "Nuovo server"', (t) async {
    await pumpHub(t, testState(me: bob));
    expect(msButton('Nuovo server'), findsNothing);
  });

  testWidgets('disk almost full: notice with the threshold', (t) async {
    await pumpHub(t, testState(api: FakeHubApi(hub: sampleHub(lowDisk: true))));
    expect(msText('Disco dell\'hub quasi pieno'), findsOneWidget);
  });

  testWidgets('golden: admin', (t) async {
    await expectHubGolden(
      t,
      'overview_admin',
      testState(setup: (s) => s.setTheme(ThemeChoice.dark)),
      size: const Size(1280, 1100),
    );
  });

  testWidgets('golden: member, light theme, disk almost full', (t) async {
    final s = testState(
      api: FakeHubApi(hub: sampleHub(me: bob, lowDisk: true)),
      setup: (s) => s.setTheme(ThemeChoice.light),
    );
    await expectHubGolden(t, 'overview_member', s, size: const Size(1280, 1200));
  });

  testWidgets('golden: no servers', (t) async {
    final s = testState(
      api: FakeHubApi(spaces: const [], events: const []),
    );
    await expectHubGolden(t, 'overview_empty', s);
  });

  testWidgets('golden: hub offline', (t) async {
    final s = testState(setup: (s) => s.debugSet(connection: HubConnection.offline));
    await expectHubGolden(t, 'overview_offline', s, size: const Size(1280, 1100));
  });

  testWidgets('golden: phone', (t) async {
    await expectHubGolden(t, 'overview_phone', testState(), size: const Size(375, 1600));
  });
}
