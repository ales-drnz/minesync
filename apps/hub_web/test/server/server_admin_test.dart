// A server's Administration tab: rename, own or inherited values, exclusions
// (system and profile ones locked, own editable), cleanup with preview,
// deletion (by typing the name; blocked with a live lock), golden. Admin only.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_hub_web/src/pages/not_found_page.dart';
import 'package:minesync_hub_web/src/pages/overview/overview_page.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../support/harness.dart';
import '../support/server_fixtures.dart';
import '../support/server_helpers.dart';

const _tall = Size(1280, 2400);
const _loc = '/server/survival/admin';

/// Text field with the accessible label [label].
Finder _input(String label) =>
    find.descendant(of: msInput(label), matching: find.byType(EditableText));

Finder _seg(String label) =>
    find.byWidgetPredicate((w) => w is MsSegmented<bool> && w.semanticLabel == label);

void main() {
  setUpAll(loadFonts);

  testWidgets('member: the tab does not exist', (t) async {
    await pumpHub(t, serverState(me: bob), location: _loc);
    await settle(t);
    expect(find.byType(NotFoundPage), findsOneWidget);
  });

  testWidgets('rename', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    expect(disabled(t, msButton('Rinomina')), isTrue);
    await t.enterText(_input('Nome'), 'Survival 2');
    await settle(t);
    await tapOn(t, msButton('Rinomina'));
    expect(lastPatch(fakeApi(s), 'survival'), contains('name: Survival 2'));
    expect(toasts(t), contains('Nome cambiato in Survival 2'));
    expect(msText('Survival 2'), findsWidgets);
  });

  testWidgets('values: inherit or customize, saving with the sections', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    // retention is already customized (20 · 24 · 3)
    expect(msText('Globale: ultime 30, 24 h, 7 giorni'), findsOneWidget);
    expect(msText('ogni 5 min'), findsOneWidget);
    await tapOn(
      t,
      find.descendant(
        of: _seg('Salvataggio automatico: origine'),
        matching: find.bySemanticsLabel('Personalizza'),
      ),
    );
    await t.enterText(_input('Minuti tra un salvataggio e l\'altro'), '10');
    await tapOn(t, msButton('Salva'));
    final p = lastPatch(fakeApi(s), 'survival')!;
    expect(p, contains('sessions: {autosaveMinutes: 10}'));
    expect(p, contains('history: {keepLast: 20, keepHours: 24, keepDays: 3}'));
    expect(p, contains('protection: {}'));
    expect(toasts(t), contains('Salvato e attivo'));
  });

  testWidgets('values: going back to "Eredita" sends the empty section', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    await tapOn(
      t,
      find.descendant(
        of: _seg('Conservazione della storia: origine'),
        matching: find.bySemanticsLabel('Eredita'),
      ),
    );
    await tapOn(t, msButton('Salva'));
    expect(lastPatch(fakeApi(s), 'survival'), contains('history: {}'));
  });

  testWidgets('values: invalid number or rejected by the hub', (t) async {
    final s = serverState(
      setup: (a) => a.failOn['updateSpace'] = const ApiError(
        ErrorCode.badRequest,
        'x',
        details: {'field': 'overrides.history.keepLast'},
      ),
    );
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    await t.enterText(_input('Ultime versioni'), 'tanti');
    await tapOn(t, msButton('Salva'));
    expect(msText('Inserisci un numero intero'), findsOneWidget);
    expect(fakeApi(s).calls.where((c) => c.startsWith('updateSpace')), isEmpty);
    await t.enterText(_input('Ultime versioni'), '0');
    await tapOn(t, msButton('Salva'));
    // on the field, not only in the notification
    expect(
      find.descendant(
        of: msInput('Ultime versioni'),
        matching: msText('Valore non valido: overrides.history.keepLast'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('exclusions: system and profile ones locked, own ones to add and remove', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    for (final p in systemExclusions) {
      expect(msText(p), findsOneWidget);
    }
    expect(msChip('Di sistema'), findsNWidgets(3));
    expect(msButton('… altre 2 dal profilo Minecraft'), findsOneWidget);
    await tapOn(t, msButton('… altre 2 dal profilo Minecraft'));
    expect(msText('*.lock'), findsOneWidget);
    expect(msButtonSem('Rimuovi logs/**'), findsNothing);

    await t.enterText(_input('Nuovo pattern'), 'bluemap/**');
    await tapOn(t, msButton('Aggiungi'));
    expect(msText('Pattern già presente'), findsOneWidget);

    await t.enterText(_input('Nuovo pattern'), 'world/backups/**');
    await tapOn(t, msButton('Aggiungi'));
    expect(
      lastPatch(fakeApi(s), 'survival'),
      contains('exclusions: [bluemap/**, world/backups/**]'),
    );
    await tapOn(t, msButtonSem('Rimuovi bluemap/**'));
    expect(lastPatch(fakeApi(s), 'survival'), contains('exclusions: [world/backups/**]'));
    expect(toasts(t), contains('bluemap/** di nuovo sincronizzato'));
  });

  testWidgets('cleanup: preview, confirmation, outcome', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: _loc, size: _tall);
    await settle(t);
    await t.pump(const Duration(milliseconds: 400));
    expect(msText('Eliminerebbe 21 versioni, circa 3,0 GB.'), findsOneWidget);
    expect(fakeApi(s).calls, contains('gcPreview survival 20'));
    // the limits of the hub, the same as in Admin
    for (final bad in ['0', '10001']) {
      await t.enterText(_input('Versioni da mantenere'), bad);
      await settle(t);
      await t.pump(const Duration(milliseconds: 400));
      expect(msText('Inserisci un numero da 1 a 10000'), findsOneWidget);
      expect(disabled(t, msButton('Pulisci Survival…')), isTrue);
    }
    await t.enterText(_input('Versioni da mantenere'), '20');
    await t.pump(const Duration(milliseconds: 400));
    await settle(t);
    await tapOn(t, msButton('Pulisci Survival…'));
    expect(msText('Pulire Survival?'), findsOneWidget);
    await tapOn(t, find.descendant(of: find.byType(MsDialog), matching: msButton('Pulisci ora')));
    expect(fakeApi(s).calls, contains('gc survival 20'));
    expect(toasts(t), contains('Pulizia completata: 21 versioni eliminate, 3,0 GB liberati'));
  });

  testWidgets('deletion: blocked with a live lock', (t) async {
    await pumpHub(t, serverState(), location: _loc, size: _tall);
    await settle(t);
    expect(msText('Non disponibile durante una partita'), findsOneWidget);
    expect(disabled(t, msButton('Elimina Survival…')), isTrue);
  });

  testWidgets('deletion: by typing the name, then the Overview', (t) async {
    final s = serverState();
    await pumpHub(t, s, location: '/server/creativo/admin', size: _tall);
    await settle(t);
    await tapOn(t, msButton('Elimina Creativo…'));
    expect(msText('Eliminare Creativo?'), findsOneWidget);
    final confirm = find.descendant(
      of: find.byType(MsDialog),
      matching: msButton('Elimina Creativo'),
    );
    expect(disabled(t, confirm), isTrue);
    await t.enterText(
      find.descendant(of: find.byType(MsDialog), matching: find.byType(EditableText)),
      'Creativo',
    );
    await settle(t);
    await tapOn(t, confirm);
    expect(fakeApi(s).calls, contains('deleteSpace creativo'));
    expect(toasts(t), contains('Creativo eliminato'));
    expect(find.byType(OverviewPage), findsOneWidget);
  });

  testWidgets('deletion refused by the hub: notice', (t) async {
    final s = serverState(setup: (a) => a.failOn['deleteSpace'] = lockedError);
    await pumpHub(t, s, location: '/server/creativo/admin', size: _tall);
    await settle(t);
    await tapOn(t, msButton('Elimina Creativo…'));
    await t.enterText(
      find.descendant(of: find.byType(MsDialog), matching: find.byType(EditableText)),
      'Creativo',
    );
    await settle(t);
    await tapOn(
      t,
      find.descendant(of: find.byType(MsDialog), matching: msButton('Elimina Creativo')),
    );
    expect(toasts(t), contains('bob sta giocando su questo server'));
  });

  testWidgets('golden: Administration', (t) async {
    await expectHubGolden(
      t,
      'server_admin',
      serverState(),
      location: _loc,
      size: const Size(1280, 2300),
      prepare: (t) async {
        await settle(t);
        await t.pump(const Duration(milliseconds: 400));
        await settle(t);
      },
    );
  });
}
