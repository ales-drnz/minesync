// Server page, header and Overview: chips and counts, lock in play (addresses
// to copy, port test), forced release with double confirmation (admin) or one
// confirmation (stale), world, server, statistics, live updates, golden.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_hub_web/src/l10n/l10n.dart';
import 'package:minesync_hub_web/src/pages/server/overview_tab.dart' show RankRow;
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../support/harness.dart';
import '../support/server_fixtures.dart';
import '../support/server_helpers.dart';

const _tall = Size(1280, 2200);

void main() {
  setUpAll(loadFonts);

  testWidgets('header: chips, #HEAD, lock, tabs with counts, HEAD zip', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: '/server/survival', size: _tall);
    await settle(t);
    expect(msText('Survival'), findsWidgets);
    expect(msText('#41'), findsWidgets);
    for (final c in ['Minecraft 1.21.1', 'Fabric 0.16.5', '42 mod', '18 GB sull\'hub']) {
      expect(find.byWidgetPredicate((w) => w is MsChip && w.label == c), findsOneWidget, reason: c);
    }
    expect(find.bySemanticsLabel(RegExp(r'^Giocatori.*4')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Storia.*41')), findsOneWidget);
    await tapOn(t, msButton('Scarica zip'));
    expect(
      fakePlatform(s).downloads.single.toString(),
      'http://192.0.2.1/api/v1/spaces/survival/generations/41/zip',
    );
  });

  testWidgets('statistics with the first short sessions: rankings visible', (t) async {
    // as on a freshly installed hub: two sessions of a few minutes (one in
    // progress) and an entry at zero; before, on the web the `1 << 62` cap was
    // 0 and the two rankings became gray error boxes
    final s = serverState(
      setup: (api) => api.spaceStats['survival'] = SpaceStats(
        kept: 40,
        sessions: [
          SessionRecord(memberId: bob.id, name: 'bob', start: at(16, 46)),
          SessionRecord(
            memberId: bob.id,
            name: 'bob',
            start: at(16, 30),
            end: at(16, 34),
            ended: SessionEnd.released,
          ),
        ],
        play: const [
          RankEntry(name: 'bob', ms: 4 * 60000),
          RankEntry(name: 'carol', ms: 0),
        ],
        hosting: [RankEntry(name: 'bob', ms: 4 * 60000, memberId: bob.id)],
      ),
    );
    await pumpHub(t, s, location: '/server/survival', size: _tall);
    await settle(t);
    expect(t.takeException(), isNull);
    expect(find.byType(ErrorWidget), findsNothing);
    expect(find.byType(RankRow), findsNWidgets(3));
    expect(msText('4 min'), findsWidgets);
  });

  testWidgets('in play: players, fixed address and direct IP to copy, port', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: '/server/survival', size: _tall);
    await settle(t);
    expect(msText('3 online: bob (host), carol, alice'), findsOneWidget);
    expect(msTextContaining('in sessione da 1 h 14 min'), findsOneWidget);
    await tapOn(t, msButtonSem('Copia indirizzo fisso'));
    await tapOn(t, msButtonSem('Copia IP diretto'));
    expect(fakePlatform(s).copied, ['zerotier.survival.minesync.internal', '192.0.2.10:25565']);
    expect(
      find.byWidgetPredicate((w) => w is MsPill && w.label == 'Porta raggiungibile'),
      findsOneWidget,
    );
    expect(msText('porta 25565 verificata dall\'hub 8 min fa'), findsOneWidget);
  });

  testWidgets('"Riprova" reruns the port test; a refusal becomes a notice', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: '/server/survival', size: _tall);
    await settle(t);
    // too soon: a gentle notice, not an error
    fakeApi(s).failOn['portCheck'] = const ApiError(ErrorCode.rateLimited, 'x');
    await tapOn(t, msButton('Riprova'));
    expect(toasts(t), contains('Verifica appena eseguita. Attendi qualche secondo.'));
    fakeApi(s).failOn.remove('portCheck');
    await tapOn(t, msButton('Riprova'));
    expect(fakeApi(s).calls, contains('portCheck survival'));
    expect(
      find.byWidgetPredicate((w) => w is MsPill && w.label == 'Verifica della porta…'),
      findsOneWidget,
    );
    // while the hub tests, no second request
    expect(disabled(t, msButton('Riprova')), isTrue);
  });

  testWidgets('admin: "Forza rilascio" asks for two confirmations', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: '/server/survival', size: _tall);
    await settle(t);
    await tapOn(t, msButton('Forza rilascio'));
    expect(msText('Forzare il rilascio di Survival?'), findsOneWidget);
    // cancelling at the first step does nothing
    await tapOn(t, msButton('Annulla'));
    expect(fakeApi(s).calls, isNot(contains('forceReleaseLock survival')));
    await tapOn(t, msButton('Forza rilascio'));
    await tapOn(t, msButton('Continua'));
    expect(msText('Confermare il rilascio forzato?'), findsOneWidget);
    expect(fakeApi(s).calls, isNot(contains('forceReleaseLock survival')));
    await tapOn(
      t,
      find.descendant(of: find.byType(MsDialog), matching: msButton('Forza rilascio')),
    );
    expect(fakeApi(s).calls, contains('forceReleaseLock survival'));
    expect(toasts(t), contains('Lock di Survival liberato'));
  });

  testWidgets('member: the active lock cannot be forced', (t) async {
    final s = serverState(me: bob);
    await pumpHub(t, s, location: '/server/survival', size: _tall);
    await settle(t);
    expect(disabled(t, msButton('Forza rilascio')), isTrue);
    expect(msTextContaining('Solo un admin può forzare un lock attivo'), findsOneWidget);
  });

  testWidgets('stale: anyone frees it with one confirmation', (t) async {
    final s = serverState(me: bob);
    await pumpHub(t, s, location: '/server/avventura', size: _tall);
    await settle(t);
    expect(msText('L\'app di carol potrebbe essersi chiusa in modo anomalo'), findsOneWidget);
    await tapOn(t, msButton('Libera il lock'));
    expect(msText('Liberare il lock di carol?'), findsOneWidget);
    await tapOn(
      t,
      find.descendant(of: find.byType(MsDialog), matching: msButton('Libera il lock')),
    );
    expect(fakeApi(s).calls, contains('forceReleaseLock avventura'));
  });

  testWidgets('release refused by the hub: notice with the reason', (t) async {
    final s = serverState(
      me: bob,
      setup: (a) => a.failOn['forceReleaseLock'] = const ApiError(ErrorCode.forbidden, 'x'),
    );
    await pumpHub(t, s, location: '/server/avventura', size: _tall);
    await settle(t);
    await tapOn(t, msButton('Libera il lock'));
    await tapOn(
      t,
      find.descendant(of: find.byType(MsDialog), matching: msButton('Libera il lock')),
    );
    expect(toasts(t), contains('Solo un admin può farlo'));
  });

  testWidgets('free: last session and how to join', (t) async {
    await pumpHub(t, serverState(), location: '/server/creativo', size: _tall);
    await settle(t);
    expect(msText('Nessuno ospita. Ultima sessione: carol, ieri 20:42–22:47.'), findsOneWidget);
    expect(
      msTextContaining('Gli altri giocatori entrano su zerotier.creativo.minesync.internal.'),
      findsOneWidget,
    );
    expect(msButton('Forza rilascio'), findsNothing);
  });

  testWidgets('world and server: level.dat, server.properties, seed to copy', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: '/server/survival', size: _tall);
    await settle(t);
    expect(msText('Survival dei Pini'), findsOneWidget);
    expect(msText('Normale (hardcore no)'), findsOneWidget);
    expect(msText('Sopravvivenza'), findsOneWidget);
    expect(msText('giorno 412, 137 h di mondo'), findsOneWidget);
    expect(msText('X 128, Y 72, Z −340'), findsOneWidget);
    await tapOn(t, msButtonSem('Copia seed'));
    expect(fakePlatform(s).copied, ['-4172144997902289642']);
    expect(msText('Benvenuti su Survival'), findsOneWidget);
    expect(msText('3 nomi'), findsOneWidget);
    expect(msText('12 chunk'), findsOneWidget);
  });

  testWidgets('statistics: rankings, sessions, the one in progress', (t) async {
    await pumpHub(t, serverState(), location: '/server/survival', size: _tall);
    await settle(t);
    expect(msText('Ore in gioco'), findsOneWidget);
    expect(msText('61 h'), findsOneWidget);
    expect(msText('5 h 42 min (bob)'), findsOneWidget);
    expect(msText('in corso'), findsOneWidget);
    expect(msText('Conservate le ultime 40 per server.'), findsOneWidget);
  });

  testWidgets('live: a new HEAD rereads world and history', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: '/server/survival', size: _tall);
    await settle(t);
    final api = fakeApi(s);
    int worldCalls() => api.calls.where((c) => c == 'world survival').length;
    expect(worldCalls(), 1);
    final sp = s.space('survival')!;
    s.debugSet(
      spaces: [
        for (final x in s.spaces)
          x.id != 'survival'
              ? x
              : SpaceSummary(
                  id: sp.id,
                  name: sp.name,
                  profile: sp.profile,
                  createdAt: sp.createdAt,
                  head: sampleGen(42, author: 'bob'),
                  lock: sp.lock,
                  dnsName: sp.dnsName,
                  world: sp.world,
                ),
      ],
    );
    await settle(t);
    expect(worldCalls(), 2);
    expect(api.calls.where((c) => c.startsWith('generations survival')).length, 2);
  });

  testWidgets('in English', (t) async {
    final s = serverState(setup: (_) {});
    s.setLang(Lang.en);
    await pumpHub(t, s, location: '/server/survival', size: _tall);
    await settle(t);
    expect(msText('Session and address'), findsOneWidget);
    expect(msText('3 online: bob (host), carol, alice'), findsOneWidget);
    expect(msText('Normal (hardcore no)'), findsOneWidget);
  });

  testWidgets('golden: Overview, admin', (t) async {
    await expectHubGolden(
      t,
      'server_overview_admin',
      serverState(),
      location: '/server/survival',
      size: const Size(1280, 2100),
      prepare: settle,
    );
  });

  testWidgets('golden: Overview, member, free server', (t) async {
    await expectHubGolden(
      t,
      'server_overview_member_free',
      serverState(me: bob),
      location: '/server/creativo',
      size: const Size(1280, 1500),
      prepare: settle,
    );
  });

  testWidgets('golden: Overview, stale', (t) async {
    await expectHubGolden(
      t,
      'server_overview_stale',
      serverState(me: bob),
      location: '/server/avventura',
      size: const Size(1280, 1500),
      prepare: settle,
    );
  });

  testWidgets('golden: Overview, phone', (t) async {
    await expectHubGolden(
      t,
      'server_overview_phone',
      serverState(),
      location: '/server/survival',
      size: const Size(375, 4300),
      prepare: settle,
    );
  });
}
