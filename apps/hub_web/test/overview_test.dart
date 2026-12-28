// Servers: figures, slabs per lock state, activity with filters and previous
// pages, «New server» only for admins, notices, golden.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_hub_web/src/pages/overview/new_server_dialog.dart';
import 'package:minesync_hub_web/src/pages/overview/overview_page.dart';
import 'package:minesync_hub_web/src/pages/server/server_page.dart';
import 'package:minesync_hub_web/src/state/hub_state.dart';
import 'package:ms_l10n/ui.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support/harness.dart';

/// A hub with [gb] free, that refuses saves below 40.
HubInfo hubWithFree(int gb, {Me me = alice}) => HubInfo(
  name: 'Homelab',
  version: sampleVersion,
  api: 1,
  time: testNow.millisecondsSinceEpoch,
  disk: DiskInfo(free: gb << 30, total: 2000 << 30, minFree: 40 << 30),
  me: me,
  dnsZone: 'minesync.internal',
);

void main() {
  setUpAll(loadFonts);

  testWidgets('summary: servers, open now, players now, disk', (t) async {
    await pumpHub(t, testState());
    expect(find.bySemanticsLabel(RegExp(r'^3\s+Server')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^1\s+Aperti ora')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^3\s+Giocatori ora')), findsOneWidget);
    expect(msText('bob, carol e alice'), findsWidgets);
    expect(msText('Disco dell\'hub, liberi 1,2 TB su 2,0 TB'), findsOneWidget);
  });

  testWidgets('slab: in play with duration and address, free, stale', (t) async {
    await pumpHub(t, testState());
    expect(msText('Survival'), findsWidgets);
    expect(msText('#41'), findsNothing);
    expect(msText('Minecraft 1.21.1, Fabric, 42 mod'), findsOneWidget);
    // opened at 16:46, it is now 18:00
    expect(msText('bob da 1 h 14 min, 3 online'), findsOneWidget);
    expect(msText('zerotier.survival.minesync.internal'), findsOneWidget);
    expect(msText('carol ha giocato ieri 22:47'), findsOneWidget);
    expect(msText('carol, nessun segnale da 3 min'), findsOneWidget);
    expect(msText('Minecraft 1.21.1, NeoForge, 214 mod'), findsOneWidget);
  });

  testWidgets('slab: my own server says "Tu"', (t) async {
    await pumpHub(t, testState(me: bob));
    expect(msText('Tu da 1 h 14 min, 3 online'), findsOneWidget);
  });

  testWidgets('slab: copies the address without opening the server', (t) async {
    final s = testState();
    await pumpHub(t, s);
    await t.tap(msButton('Copia indirizzo'));
    await settle(t);
    expect(fakePlatform(s).copied, ['zerotier.survival.minesync.internal']);
    expect(find.byType(ServerPage), findsNothing);
  });

  testWidgets('the slab leads to the server page', (t) async {
    await pumpHub(t, testState());
    await t.tap(
      find.byWidgetPredicate((w) => w is MsSlab && w.semanticLabel == 'Creativo, Libero'),
    );
    await settle(t);
    expect(find.byWidgetPredicate((w) => w is ServerPage && w.id == 'creativo'), findsOneWidget);
    expect(documentTitle(t), 'Creativo: Panoramica (Homelab)');
  });

  testWidgets('activity: sentences, filters', (t) async {
    await pumpHub(t, testState());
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
      setup: (s) => s.debugSet(events: older.sublist(16), eventsMore: true),
    );
    await pumpHub(t, s, size: const Size(1280, 1600));
    expect(msText('p30 ha salvato sull\'hub'), findsOneWidget);
    expect(msText('p24 ha salvato sull\'hub'), findsNothing);
    await t.tap(find.bySemanticsLabel('Mostra le precedenti'));
    await t.pump();
    expect(msText('p24 ha salvato sull\'hub'), findsOneWidget);
    expect(api.calls.where((c) => c.startsWith('events')), isEmpty);
    await t.tap(find.bySemanticsLabel('Mostra le precedenti'));
    await t.pump();
    await t.pump();
    expect(api.calls, contains('events after=null before=17'));
    expect(s.events.length, 30);
  });

  testWidgets('older activity that cannot be read is said, and asked again', (t) async {
    final api = FakeHubApi();
    final s = testState(api: api, setup: (s) => s.debugSet(eventsMore: true));
    api.failWith = const ApiError(ErrorCode.internal, 'boom');
    await pumpHub(t, s, size: const Size(1280, 1200));
    await t.tap(msButton('Mostra le precedenti'));
    await t.pump();
    await t.pump();
    final failed = msText(EventStrings.of(Lang.it).olderFailed);
    expect(failed, findsOneWidget);
    api.failWith = null;
    await t.tap(msButton('Mostra le precedenti'));
    await t.pump();
    await t.pump();
    expect(failed, findsNothing);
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

  testWidgets('no servers: an admin has one button, a member none', (t) async {
    await pumpHub(
      t,
      testState(
        api: FakeHubApi(spaces: const [], events: const []),
      ),
    );
    expect(msButton('Nuovo server'), findsOneWidget);
    await pumpHub(
      t,
      testState(
        me: bob,
        api: FakeHubApi(
          hub: sampleHub(me: bob),
          spaces: const [],
          events: const [],
        ),
      ),
    );
    expect(msButton('Nuovo server'), findsNothing);
    expect(msText('I server creati dagli admin compaiono qui.'), findsOneWidget);
  });

  testWidgets('disk: nothing at 9 %, then nearly full, then full', (t) async {
    final s = testState(api: FakeHubApi(hub: sampleHub(lowDisk: true)));
    await pumpHub(t, s);
    expect(msTextContaining('Disco dell\'hub quasi pieno'), findsNothing);
    s.debugSet(hub: hubWithFree(60));
    await t.pump();
    expect(msText('Disco dell\'hub quasi pieno'), findsOneWidget);
    expect(msTextContaining('Sotto 40 GB'), findsOneWidget);
    s.debugSet(hub: hubWithFree(30));
    await t.pump();
    expect(msText('Disco dell\'hub pieno'), findsOneWidget);
    expect(msTextContaining('almeno 40 GB'), findsOneWidget);
    await t.tap(msButton('Storia e disco'));
    await settle(t);
    expect(find.byType(OverviewPage), findsNothing);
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
      api: FakeHubApi(hub: hubWithFree(60, me: bob)),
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
