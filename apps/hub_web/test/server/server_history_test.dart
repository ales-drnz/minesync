// History tab: rows (HEAD, restore of, damaged files), zip for everyone,
// differences with the previous one and damaged files, restore and deletion
// (admin, confirmations, blocked by a live lock), a single file restored, search
// and filters, previous pages, empty state, golden.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import '../support/harness.dart';
import '../support/server_fixtures.dart';
import '../support/server_helpers.dart';

const _tall = Size(1280, 2000);
const _loc = '/server/survival/history';

/// Survival without a lock: it can be restored.
void _free(FakeHubApi a) => a.spaceList = [
  for (final sp in a.spaceList)
    sp.id != 'survival'
        ? sp
        : SpaceSummary(
            id: sp.id,
            name: sp.name,
            profile: sp.profile,
            createdAt: sp.createdAt,
            head: sp.head,
            lock: null,
            world: sp.world,
          ),
];

Finder _dialogButton(String label) =>
    find.descendant(of: find.byType(MsDialog), matching: msButton(label));

/// Numbers of the versions listed.
List<int> _rows(WidgetTester t) => [
  for (final r in t.widgetList<VersionRow>(find.byType(VersionRow))) r.version.n,
];

/// Row of a version.
Finder _row(int n) => find.byWidgetPredicate((w) => w is VersionRow && w.version.n == n);

void main() {
  setUpAll(loadFonts);

  testWidgets('rows: HEAD, restore of, damaged, author and size, zip', (t) async {
    final s = serverState(me: bob);
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    expect(msTextContaining('41 versioni'), findsOneWidget);
    expect(msTextContaining('18 GB in totale, 6,0 GB occupati sull\'hub'), findsOneWidget);
    expect(msChip('Attuale'), findsOneWidget);
    expect(msText('Ripristino della versione 37'), findsOneWidget);
    expect(msChip('2 regioni danneggiate'), findsOneWidget);
    expect(msText('Prima del drago'), findsOneWidget);
    expect(msTextContaining('oggi 17:56'), findsWidgets);
    expect(msTextContaining('1.284 file'), findsWidgets);
    expect(msTextContaining('51 file cambiati'), findsOneWidget);
    // a member downloads but neither restores nor deletes
    await tapOn(t, _row(39));
    expect(msButton('Ripristina #39…'), findsNothing);
    expect(msButtonSem('Elimina la versione #39'), findsNothing);
    await tapOn(t, msButtonSem('Scarica lo zip di #39'));
    expect(
      fakePlatform(s).downloads.single.toString(),
      'http://192.0.2.1/api/v1/spaces/survival/generations/39/zip',
    );
  });

  testWidgets('admin: no restore or deletion on the HEAD', (t) async {
    await pumpHub(t, serverState(), location: _loc, size: _tall);
    await settle(t);
    expect(msButtonSem('Scarica lo zip di #41'), findsOneWidget);
    expect(msButtonSem('Ripristina #41…'), findsNothing);
    expect(msButtonSem('Elimina la versione #41'), findsNothing);
    await tapOn(t, _row(40));
    expect(msButtonSem('Ripristina #40…'), findsOneWidget);
    expect(msButtonSem('Elimina la versione #40'), findsOneWidget);
  });

  testWidgets('differences: groups with totals and what is not shown, damaged files', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    await tapOn(t, _row(40));
    expect(fakeApi(s).calls, contains('diff survival 40'));
    expect(msText('Differenze con la #39'), findsOneWidget);
    expect(msText('Mostrati 2 file su 48'), findsOneWidget);
    await tapOn(t, find.bySemanticsLabel(RegExp('^Rimossi')));
    expect(msText('world/data/raids.dat'), findsOneWidget);
    await tapOn(t, find.bySemanticsLabel(RegExp('^Aggiunti')));
    expect(msText('Nessun file'), findsOneWidget);
    expect(msText('2 file danneggiati in questa versione'), findsOneWidget);
    expect(msText('3 su 1.024 chunk illeggibili, ultima integra: #39'), findsOneWidget);
    // without an intact generation the button is disabled
    final files = find.byWidgetPredicate((w) => w is MsButton && w.label == 'Ripristina il file…');
    expect([for (final b in t.widgetList<MsButton>(files)) b.onPressed == null], [false, true]);
  });

  testWidgets('member: damaged files ask for an admin', (t) async {
    await pumpHub(
      t,
      serverState(me: bob),
      location: _loc,
      size: _tall,
    );
    await settle(t);
    await tapOn(t, _row(40));
    expect(msText('Richiede un admin'), findsNWidgets(2));
    expect(msButton('Ripristina il file…'), findsNothing);
  });

  testWidgets('restore: blocked while someone plays', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    await tapOn(t, _row(39));
    await tapOn(t, msButtonSem('Ripristina #39…'));
    expect(msText('Ripristinare la #39?'), findsOneWidget);
    expect(msText('Operazione non disponibile'), findsOneWidget);
    expect(disabled(t, _dialogButton('Ripristina come #42')), isTrue);
    await tapOn(t, _dialogButton('Annulla'));
    expect(fakeApi(s).calls.where((c) => c.startsWith('restore ')), isEmpty);
  });

  testWidgets('restore: creates a new generation', (t) async {
    final s = serverState(setup: _free);
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    await tapOn(t, _row(37));
    await tapOn(t, msButtonSem('Ripristina #37…'));
    expect(msTextContaining('diventa la nuova versione #42'), findsOneWidget);
    expect(msTextContaining('dalla #38 alla #41 restano nella storia'), findsOneWidget);
    await tapOn(t, _dialogButton('Ripristina come #42'));
    expect(fakeApi(s).calls, contains('restore survival 37'));
    expect(toasts(t), contains('#37 ripristinata come #42'));
    // the history is reread
    expect(fakeApi(s).calls.where((c) => c.startsWith('generations survival')).length, 2);
  });

  testWidgets('restore refused by the hub: notice with who is playing', (t) async {
    final s = serverState(
      setup: (a) {
        _free(a);
        a.failOn['restore'] = lockedError;
      },
    );
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    await tapOn(t, _row(39));
    await tapOn(t, msButtonSem('Ripristina #39…'));
    await tapOn(t, _dialogButton('Ripristina come #42'));
    expect(toasts(t), contains('bob sta giocando su questo server'));
  });

  testWidgets('deletion: irreversible, shows how much it frees', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    await tapOn(t, _row(39));
    await tapOn(t, msButtonSem('Elimina la versione #39'));
    expect(msText('Eliminare #39?'), findsOneWidget);
    expect(msTextContaining('si liberano circa 120 MB'), findsOneWidget);
    expect(fakeApi(s).calls, contains('freed survival 39'));
    await tapOn(t, _dialogButton('Elimina #39'));
    expect(fakeApi(s).calls, contains('deleteGeneration survival 39'));
    expect(toasts(t), contains('#39 eliminata'));
    expect(toastTexts(t), contains('Liberati 120 MB'));
  });

  testWidgets('a single file is restored from the version where it was intact', (t) async {
    final s = serverState(setup: _free);
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    await tapOn(t, _row(40));
    await tapOn(t, msButtonSem('Ripristina world/region/r.-1.2.mca'));
    expect(msText('Ripristinare il file integro?'), findsOneWidget);
    await tapOn(t, _dialogButton('Ripristina il file'));
    expect(fakeApi(s).calls, contains('restoreFile survival world/region/r.-1.2.mca 39'));
    expect(toasts(t), contains('world/region/r.-1.2.mca ripristinato'));
  });

  testWidgets('search by #N and filters', (t) async {
    await pumpHub(t, serverState(), location: _loc, size: _tall);
    await settle(t);
    await t.enterText(find.byType(EditableText).first, '#37');
    await settle(t);
    expect(_rows(t), [37]);
    await t.enterText(find.byType(EditableText).first, '');
    await settle(t);
    await tapOn(t, find.bySemanticsLabel('Ripristini'));
    expect(_rows(t), [40]);
    await tapOn(t, find.bySemanticsLabel('Con problemi'));
    expect(_rows(t), [40]);
  });

  testWidgets('previous pages with before', (t) async {
    final s = serverState(
      setup: (a) =>
          a.history['survival'] = [for (var n = 41; n >= 1; n--) sampleGen(n, ts: at(10, 0))],
    );
    await pumpHub(t, s, location: _loc, size: const Size(1280, 6000));
    await settle(t);
    expect(_row(22), findsOneWidget);
    expect(_row(21), findsNothing);
    await tapOn(t, msButton('Mostra le precedenti (21)'));
    expect(fakeApi(s).calls, contains('generations survival 22'));
    expect(_row(21), findsOneWidget);
  });

  testWidgets('newer and older go through the history', (t) async {
    await pumpHub(t, serverState(), location: _loc, size: _tall);
    await settle(t);
    expect(disabled(t, msButtonSem('Versione successiva')), isTrue);
    await tapOn(t, msButtonSem('Versione precedente'));
    expect(t.widget<VersionRow>(_row(40)).selected, isTrue);
    await tapOn(t, _row(37));
    expect(disabled(t, msButtonSem('Versione precedente')), isTrue);
  });

  testWidgets('long list: the version stays on the screen beside its row', (t) async {
    final s = serverState(
      setup: (a) =>
          a.history['survival'] = [for (var n = 41; n >= 1; n--) sampleGen(n, ts: at(10, 0))],
    );
    const window = Size(1440, 900);
    await pumpHub(t, s, location: _loc, size: window);
    await settle(t);
    await tapOn(t, _row(25));
    final zip = msButtonSem('Scarica lo zip di #25');
    expect(Offset.zero & window, predicate<Rect>((w) => w.contains(t.getCenter(zip))));
    // and works where it is seen
    await t.tap(zip);
    expect(fakePlatform(s).downloads.single.path, endsWith('/generations/25/zip'));
  });

  testWidgets('phone: the version over the list, then back where it was', (t) async {
    final s = serverState(
      setup: (a) =>
          a.history['survival'] = [for (var n = 41; n >= 1; n--) sampleGen(n, ts: at(10, 0))],
    );
    await pumpHub(t, s, location: _loc, size: const Size(390, 844));
    await settle(t);
    // nothing is read before a version is opened
    expect(fakeApi(s).calls.where((c) => c.startsWith('diff')), isEmpty);
    await t.ensureVisible(_row(30));
    await t.pump();
    final y = t.getTopLeft(_row(30)).dy;
    await tapOn(t, _row(30));
    expect(_row(30), findsNothing);
    final back = find.descendant(of: find.byType(MsBackButton), matching: msButton('Storia'));
    expect(t.getTopLeft(back).dy, greaterThanOrEqualTo(0));
    await tapOn(t, back);
    expect(t.getTopLeft(_row(30)).dy, moreOrLessEquals(y, epsilon: 1));
  });

  testWidgets('no generation: empty state', (t) async {
    await pumpHub(t, serverState(), location: '/server/creativo/history');
    await settle(t);
    expect(msText('Nessuna versione'), findsOneWidget);
  });

  testWidgets('golden: History, admin, differences open', (t) async {
    await expectHubGolden(
      t,
      'server_history_admin',
      serverState(),
      location: _loc,
      size: const Size(1280, 1100),
      prepare: (t) async {
        await settle(t);
        await t.tap(_row(40));
        await settle(t);
      },
    );
  });

  testWidgets('golden: History, member', (t) async {
    await expectHubGolden(
      t,
      'server_history_member',
      serverState(me: bob),
      location: _loc,
      size: const Size(1280, 1000),
      prepare: settle,
    );
  });

  testWidgets('golden: History, a version on a phone', (t) async {
    await expectHubGolden(
      t,
      'server_history_phone',
      serverState(),
      location: _loc,
      size: const Size(390, 1700),
      prepare: (t) async {
        await settle(t);
        await tapOn(t, _row(40));
      },
    );
  });

  testWidgets('golden: History, empty', (t) async {
    await expectHubGolden(
      t,
      'server_history_empty',
      serverState(me: bob),
      location: '/server/creativo/history',
      size: const Size(1280, 700),
      prepare: settle,
    );
  });

  testWidgets('golden: deletion confirmation', (t) async {
    await expectHubGolden(
      t,
      'server_history_delete_dialog',
      serverState(),
      location: _loc,
      size: const Size(1280, 900),
      prepare: (t) async {
        await settle(t);
        await t.tap(_row(39));
        await settle(t);
        await t.tap(msButtonSem('Elimina la versione #39'));
        await settle(t);
      },
    );
  });
}
