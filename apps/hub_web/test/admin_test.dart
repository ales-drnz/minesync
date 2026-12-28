// Admin area: each section with its edits (PATCH body), validation errors on
// the field, «Restore» and default, confirmations (roles, cleanup, tokens),
// Telegram errors, live update when another admin changes something, golden of
// each section.
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:minesync_hub_web/src/pages/admin/sections/system_section.dart';
import 'package:minesync_hub_web/src/pages/server/server_page.dart';
import 'package:minesync_hub_web/src/router.dart';
import 'package:minesync_hub_web/src/state/hub_state.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support/admin_fixtures.dart';
import 'support/harness.dart';

/// Admin state with the fake Admin area API.
(HubState, AdminFakeApi) adminState({Me me = alice}) {
  final api = AdminFakeApi(hub: sampleHub(me: me));
  return (testState(api: api), api);
}

Future<void> openAdmin(
  WidgetTester t,
  HubState s,
  String section, {
  Size size = const Size(1280, 2400),
}) async {
  await pumpHub(t, s, location: '/admin/$section', size: size);
  await settle(t);
}

/// Waits for the autosave.
Future<void> autosave(WidgetTester t) async {
  await t.pump(const Duration(milliseconds: 1300));
  await settle(t);
}

/// Button with the screen reader label [label].
Finder semButton(String label) =>
    find.byWidgetPredicate((w) => w is MsButton && (w.semanticLabel ?? w.label) == label);

/// Texts of the row of [server] in the cleanup preview.
List<String> previewRow(WidgetTester t, String server) {
  final table = t.widget<MsTable>(find.byType(MsTable));
  final row = table.rows.firstWhere((r) => (r.first as MsText).text!.startsWith(server));
  return [for (final c in row) (c as MsText).text!];
}

/// A PATCH of [section] with exactly [fields].
void expectPatch((String, Map<String, Object?>) p, String section, Map<String, Object?> fields) {
  expect(p.$1, section);
  expect(p.$2, fields);
}

Finder toastTitled(String title) =>
    find.byWidgetPredicate((w) => w is MsToast && w.data.text == title);

void main() {
  setUpAll(loadFonts);

  group('General', () {
    testWidgets('name: PATCH after the pause, Modificato, era, Ripristina', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'general');
      expect(msText('Predefinito: MineSync, 7 di 40 caratteri'), findsOneWidget);
      await t.enterText(msInput('Nome dell\'hub'), 'Hub nuovo');
      await t.pump();
      // before the pause no PATCH, the changes bar is there
      expect(api.patches, isEmpty);
      expect(msText('modifica non salvata'), findsOneWidget);
      await autosave(t);
      expectPatch(api.patches.single, 'general', {'name': 'Hub nuovo'});
      expect(toastTitled('Salvato e attivo'), findsOneWidget);
      expect(msChip('Modificato'), findsOneWidget);
      expect(msText('era Homelab'), findsOneWidget);
      await t.tap(msButton('Ripristina'));
      await autosave(t);
      expectPatch(api.patches.last, 'general', {'name': 'Homelab'});
    });

    testWidgets('empty name: error on the field, no PATCH', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'general');
      await t.enterText(msInput('Nome dell\'hub'), '   ');
      await autosave(t);
      expect(msText('Inserisci un nome'), findsOneWidget);
      expect(api.patches, isEmpty);
    });

    testWidgets('language: one tap and it saves', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'general');
      await t.tap(find.bySemanticsLabel('English').last);
      await autosave(t);
      expectPatch(api.patches.single, 'general', {'language': 'en'});
    });

    testWidgets('Salva e applica right away, Annulla drops the draft', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'general');
      await t.enterText(msInput('Nome dell\'hub'), 'Altro nome');
      await t.pump();
      await t.tap(msButton('Annulla'));
      await autosave(t);
      expect(api.patches, isEmpty);
      expect(find.text('Homelab'), findsWidgets);
      await t.enterText(msInput('Nome dell\'hub'), 'Altro nome');
      await t.pump();
      await t.tap(msButton('Salva e applica'));
      await settle(t);
      expectPatch(api.patches.single, 'general', {'name': 'Altro nome'});
    });

    testWidgets('another admin changes the name: the page updates (settings event)', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'general');
      api.hubSettings = HubSettings(
        sections: const SettingsSections(general: GeneralSettings(name: 'Hub di carol')),
        changed: SettingsChange(by: 'carol', byId: carol.id, at: at(17, 59), section: 'general'),
      );
      s.debugSet(events: [...s.events.reversed, settingsEvent(99, 'general')]);
      await settle(t);
      expect(find.text('Hub di carol'), findsWidgets);
      expect(msTextContaining('Ultima modifica: carol, oggi 17:59'), findsOneWidget);
      expect(api.patches, isEmpty);
    });
  });

  group('validation', () {
    testWidgets('out of limits: local error with the limits, no PATCH', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'members');
      await t.enterText(msInput('Aggiorna l\'elenco dei membri ogni'), '5');
      await autosave(t);
      expect(msText('Scrivi un numero da 10 a 3.600'), findsOneWidget);
      expect(api.patches, isEmpty);
    });

    testWidgets('rejected by the hub (details.field): error on that field', (t) async {
      final (s, api) = adminState();
      api.patchError = fieldError('sessions.autosaveMinutes');
      await openAdmin(t, s, 'sessions');
      await t.enterText(msInput('Salvataggio automatico ogni'), '7');
      await autosave(t);
      expectPatch(api.patches.single, 'sessions', {'autosaveMinutes': 7});
      expect(msText('Scrivi un numero da 1 a 1.440'), findsOneWidget);
      expect(toastTitled('Valore non valido: sessions.autosaveMinutes'), findsOneWidget);
    });

    testWidgets('Usa il predefinito restores the factory value', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'history');
      // keepDays is 14, the default 7
      expect(msText('Predefinito: 7 giorni'), findsOneWidget);
      await t.tap(msButton('Usa il predefinito'));
      await autosave(t);
      expectPatch(api.patches.single, 'history', {'keepDays': 7});
    });
  });

  group('History and disk', () {
    testWidgets('disk, space per server and preview with the draft rules', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'history');
      expect(api.calls, contains('gcPreview keep=null history=30/24/14'));
      expect(msTextContaining('soglia di blocco: 1,0 GB'), findsOneWidget);
      expect(previewRow(t, 'Creativo'), ['Creativo', '128', '44', 'circa 3,9 GB']);
      expect(previewRow(t, 'Avventura').first, 'Avventura, regole proprie');
      await t.enterText(msInput('Conserva sempre le ultime'), '10');
      await t.pump(const Duration(milliseconds: 500));
      await settle(t);
      expect(api.calls, contains('gcPreview keep=null history=10/24/14'));
      expect(previewRow(t, 'Survival').sublist(0, 3), ['Survival', '41', '24']);
    });

    testWidgets('minimum space: the higher of the two applies, with today\'s value', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'history');
      // 2 % of 2 TB = 40 GB > 1 GB
      expect(msText('Attualmente 40 GB (il 2 % di 2,0 TB)'), findsOneWidget);
      await t.enterText(msInput('Spazio libero minimo GB'), '100');
      await t.pump();
      expect(msText('Attualmente 100 GB (i 100 GB)'), findsOneWidget);
      await autosave(t);
      expectPatch(api.patches.single, 'disk', {'minFreeGiB': 100});
    });

    testWidgets('manual cleanup: preview, confirmation, POST /gc', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'history');
      expect(api.calls, contains('gcPreview keep=20 history=null'));
      expect(msTextContaining('Eliminerebbe '), findsOneWidget);
      await t.tap(msButton('Pulisci tutti i server…'));
      await settle(t);
      expect(msText('Pulire tutti i server?'), findsOneWidget);
      await t.tap(msButton('Annulla'));
      await settle(t);
      expect(api.calls.where((c) => c.startsWith('gc ')), isEmpty);
      await t.tap(msButton('Pulisci tutti i server…'));
      await settle(t);
      await t.tap(msButton('Pulisci ora'));
      await settle(t);
      expect(api.calls, contains('gc null 20'));
      expect(
        toastTitled('Pulizia completata: 118 versioni eliminate, 5,0 GB liberati'),
        findsOneWidget,
      );
    });
  });

  group('Access and members', () {
    testWidgets('ZTNET, masked values with the variable, members', (t) async {
      final (s, _) = adminState();
      await openAdmin(t, s, 'members');
      expect(msText('Connesso a ZTNET'), findsOneWidget);
      expect(msTextContaining(', 3 membri autorizzati sulla rete.'), findsOneWidget);
      expect(msText('•••••••••••• 7f2a'), findsOneWidget);
      expect(msText('ZTNET_API_TOKEN'), findsOneWidget);
      // the variable sits below the label, with the padlock: no repeated
      // «set at start» chips
      expect(msText('impostato all\'avvio'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is MsSettingRow && w.source != null && w.sourceLabel == 'impostato all\'avvio',
        ),
        findsNWidgets(3),
      );
      expect(msText('Tu, admin da configurazione'), findsOneWidget);
      expect(msText('Non rimovibile'), findsOneWidget);
      expect(msText('Non autorizzato'), findsOneWidget);
      expect(msText('Senza nome'), findsOneWidget);
      expect(semButton('Rendi membro alice'), findsNothing);
    });

    testWidgets('Verifica ora rereads ZTNET', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'members');
      await t.tap(msButton('Verifica ora'));
      await settle(t);
      expect(api.calls, contains('refreshMembers'));
      expect(toastTitled('ZTNET verificato'), findsOneWidget);
    });

    testWidgets('Rendi admin: confirmation, role PUT; Annulla changes nothing', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'members');
      await t.tap(semButton('Rendi admin bob'));
      await settle(t);
      expect(msText('Rendere admin bob?'), findsOneWidget);
      await t.tap(msButton('Annulla'));
      await settle(t);
      expect(api.calls.where((c) => c.startsWith('setRole')), isEmpty);
      await t.tap(semButton('Rendi admin bob'));
      await settle(t);
      await t.tap(msButton('Rendi admin'));
      await settle(t);
      expect(api.calls, contains('setRole ${bob.id} admin'));
      expect(toastTitled('bob ora è admin'), findsOneWidget);
      expect(semButton('Rendi membro bob'), findsOneWidget);
    });

    testWidgets('409 last_admin and from_config: the reason in a notification', (t) async {
      final (s, api) = adminState();
      api.roleError = const ApiError(ErrorCode.lastAdmin, 'last admin');
      await openAdmin(t, s, 'members');
      await t.tap(semButton('Rendi membro carol'));
      await settle(t);
      await t.tap(msButton('Rendi membro'));
      await settle(t);
      expect(toastTitled('Serve almeno un admin'), findsOneWidget);
      api.roleError = const ApiError(ErrorCode.fromConfig, 'from config');
      await t.tap(semButton('Rendi membro carol'));
      await settle(t);
      await t.tap(msButton('Rendi membro'));
      await settle(t);
      expect(toastTitled('Questo admin è fissato nella configurazione dell\'hub'), findsOneWidget);
    });

    testWidgets('search by name, node id or IP', (t) async {
      final (s, _) = adminState();
      await openAdmin(t, s, 'members');
      await t.enterText(msInput('Cerca membro'), '192.0.2.12');
      await t.pump();
      expect(msText('carol'), findsOneWidget);
      expect(msText('bob'), findsNothing);
      await t.enterText(msInput('Cerca membro'), 'zzz');
      await t.pump();
      expect(msText('Nessun membro corrisponde alla ricerca'), findsOneWidget);
    });
  });

  group('Sessions and protections', () {
    testWidgets('server with own values and link to its Administration', (t) async {
      final (s, _) = adminState();
      await openAdmin(t, s, 'sessions');
      expect(msText('1 server ha valori propri'), findsOneWidget);
      expect(
        msText('Avventura: salvataggio ogni 10 min, 3 riavvii. Gli altri ereditano questi.'),
        findsOneWidget,
      );
      await t.tap(msButton('Apri Avventura'));
      await settle(t);
      expect(find.byWidgetPredicate((w) => w is ServerPage && w.id == 'avventura'), findsOneWidget);
    });

    testWidgets('automatic shutdown: switch and minutes', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'sessions');
      await t.tap(find.bySemanticsLabel('Arresta il server se resta vuoto').last);
      await autosave(t);
      expectPatch(api.patches.single, 'sessions', {'autostop': false});
    });

    testWidgets('threshold: example on a real server, PATCH with the ratio', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'protection');
      expect(
        msText('Su Survival (1.200 file) un salvataggio che ne toglie più di 480 viene rifiutato.'),
        findsOneWidget,
      );
      await t.enterText(msInput('Rifiuta i salvataggi che tolgono più del'), '25');
      await t.pump();
      expect(msTextContaining('più di 300 viene rifiutato'), findsOneWidget);
      await autosave(t);
      expectPatch(api.patches.single, 'protection', {'massDeleteRatio': 0.25});
      await t.enterText(msInput('Solo se il server ha almeno'), '5000');
      await t.pump();
      expect(
        msText('Su Survival (1.200 file) la regola non si applica: servono almeno 5.000 file.'),
        findsOneWidget,
      );
    });

    testWidgets('statistics: sessions kept', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'stats');
      await t.enterText(msInput('Sessioni conservate per server'), '80');
      await autosave(t);
      expectPatch(api.patches.single, 'stats', {'sessionsKept': 80});
    });
  });

  group('Exclusions', () {
    testWidgets('add and remove patterns; system ones are locked', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'exclusions');
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is MsSegmented<Profile> &&
              w.segments.first.label == 'Minecraft' &&
              w.segments.first.count == '3',
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Rimuovi .minesync*'), findsNothing);
      await t.enterText(msInput('Nuovo pattern'), 'bluemap/**');
      await t.tap(msButton('Aggiungi'));
      // the page scrolls to keep the box in view above the bar
      await settle(t);
      await t.tap(find.bySemanticsLabel('Rimuovi logs/**'));
      await autosave(t);
      final (sec, f) = api.patches.single;
      expect(sec, 'exclusions');
      final list = f['minecraft']! as List;
      expect(list, contains('bluemap/**'));
      expect(list, isNot(contains('logs/**')));
      await t.enterText(msInput('Nuovo pattern'), '*.lock');
      await t.tap(msButton('Aggiungi'));
      await t.pump();
      expect(msText('Pattern già presente'), findsOneWidget);
    });

    testWidgets('try a path: excluded by which rule, or it goes to the hub', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'exclusions');
      await t.enterText(msInput('Verifica un percorso'), 'logs/latest.log');
      await settle(t);
      expect(api.calls, contains('testExclusion logs/latest.log ${minecraftExclusions.length}'));
      expect(msState('Escluso'), findsOneWidget);
      expect(msText('logs/**'), findsWidgets);
      await t.enterText(msInput('Verifica un percorso'), 'world/region/r.0.0.mca');
      await settle(t);
      expect(msState('Inviato all\'hub'), findsOneWidget);
      // the answer follows the patterns
      await t.enterText(msInput('Nuovo pattern'), 'world/**');
      await t.tap(msButton('Aggiungi'));
      await settle(t);
      expect(msState('Escluso'), findsOneWidget);
      await autosave(t);
    });
  });

  group('Telegram', () {
    testWidgets('state and token never shown in full', (t) async {
      final (s, _) = adminState();
      await openAdmin(t, s, 'telegram');
      expect(msText('Attivo nella chat «Amici del server»'), findsOneWidget);
      expect(
        msText('Ultimo messaggio oggi 17:52: «Survival salvato sull\'hub». Nessun errore.'),
        findsOneWidget,
      );
      expect(msText('•••••••••••• 0000'), findsOneWidget);
    });

    testWidgets('test message: delivered, or 502, 429, 400 below the button', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'telegram');
      await t.tap(msButton('Invia un messaggio di prova'));
      await settle(t);
      expect(toastTitled('Messaggio di prova ricevuto alle 17:58'), findsOneWidget);
      api.telegramTestError = upstreamError('Bad Request: chat not found');
      await t.tap(msButton('Invia un messaggio di prova'));
      await settle(t);
      expect(
        msText(
          'Invio di prova non riuscito: Errore del servizio esterno: Bad Request: chat not found',
        ),
        findsOneWidget,
      );
      api.telegramTestError = const ApiError(ErrorCode.rateLimited, 'slow down');
      await t.tap(msButton('Invia un messaggio di prova'));
      await settle(t);
      expect(
        msText('Invio di prova non riuscito: Troppe richieste: riprova tra qualche secondo'),
        findsOneWidget,
      );
      api.telegramTestError = const ApiError(ErrorCode.badRequest, 'nothing configured');
      await t.tap(msButton('Invia un messaggio di prova'));
      await settle(t);
      expect(msText('Invio di prova non riuscito: Richiesta non valida'), findsOneWidget);
    });

    testWidgets('test of a row\'s topic', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'telegram');
      expect(msText('Chat principale'), findsNWidgets(2));
      await t.tap(semButton('Verifica il topic di Creativo'));
      await settle(t);
      expect(api.calls, contains('testTelegram space=creativo topic=null chat=null'));
      expect(msText('Ricevuto alle 17:58'), findsOneWidget);
    });

    testWidgets('Trova chat and Usa questa: the chat is saved', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'telegram');
      await t.tap(msButton('Trova chat'));
      await settle(t);
      expect(msText('Gruppo di prova'), findsOneWidget);
      await t.tap(msButton('Usa questa'));
      await autosave(t);
      expect(api.telegramPatches.single, {'chat': '-1000000000002'});
    });

    testWidgets('what to announce and minutes: PATCH /telegram', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'telegram');
      await t.tap(find.bySemanticsLabel(RegExp('^Avvisi')).first);
      await t.enterText(msInput('Unisci chiusura e riapertura entro'), '5');
      await autosave(t);
      expect(api.telegramPatches.single, {
        'notify': {'open': true, 'close': true, 'alerts': false, 'status': true},
        'coalesceMinutes': 5,
      });
    });

    testWidgets('Sostituisci and Rimuovi the token', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'telegram');
      await t.tap(msButton('Sostituisci…'));
      await settle(t);
      await t.enterText(
        find.descendant(of: find.byType(MsDialog), matching: find.byType(MsTextInput)),
        '123:${'a' * 35}',
      );
      await t.tap(msButton('Salva'));
      await settle(t);
      expect(api.telegramPatches.single, {'token': '123:${'a' * 35}'});
      expect(msText('•••••••••••• aaaa'), findsOneWidget);
      await t.tap(msButton('Rimuovi…'));
      await settle(t);
      await t.tap(msButton('Rimuovi il token'));
      await settle(t);
      expect(api.telegramPatches.last, {'enabled': false, 'removeToken': true});
      expect(msText('Nessun token'), findsOneWidget);
    });
  });

  group('System and frame', () {
    testWidgets('read-only values with the environment variable', (t) async {
      final (s, _) = adminState();
      await openAdmin(t, s, 'system');
      expect(msText('0.1.0 (build 2026-11-14)'), findsOneWidget);
      expect(msText('12 giorni 4 ore'), findsOneWidget);
      expect(msText('MINESYNC_ADDR'), findsOneWidget);
      expect(msText('zona minesync.internal su :53'), findsOneWidget);
      expect(msText('Chiave presente'), findsOneWidget);
      expect(msText('build 3f9a1c2b7d4e'), findsOneWidget);
      await t.tap(msButton('Copia diagnostica'));
      await settle(t);
      expect(fakePlatform(s).copied.single, startsWith('MineSync hub 0.1.0 (2026-11-14)'));
    });

    testWidgets('System: long data folder on one row, no ellipsis', (t) async {
      final (s, _) = adminState();
      await openAdmin(t, s, 'system');
      final section = find.byType(SystemSection);
      // the folder is as tall as another one-line monospace value
      final dir = find.descendant(of: section, matching: msText('/home/alice/minesync/hub-data'));
      final tz = find.descendant(of: section, matching: msText('Europe/Rome'));
      expect(dir, findsOneWidget);
      expect(t.getSize(dir).height, t.getSize(tz).height);
      // the variable sits below the label, not beside the value
      expect(
        t.getTopLeft(find.descendant(of: section, matching: msText('MINESYNC_DATA'))).dy,
        greaterThan(
          t.getTopLeft(find.descendant(of: section, matching: msText('Cartella dati'))).dy,
        ),
      );
      // no text with ellipsis and none cut
      for (final e in find.descendant(of: section, matching: find.byType(Text)).evaluate()) {
        expect((e.widget as Text).overflow, isNot(TextOverflow.ellipsis));
      }
      for (final e in find.descendant(of: section, matching: find.byType(RichText)).evaluate()) {
        final r = e.renderObject! as RenderParagraph;
        expect(r.didExceedMaxLines, isFalse, reason: r.text.toPlainText());
      }
    });

    testWidgets('status strip and signals in the menu', (t) async {
      final (s, _) = adminState();
      await openAdmin(t, s, 'general');
      expect(msText('3 membri, 2 admin'), findsOneWidget);
      expect(msText('liberi 1,2 TB'), findsOneWidget);
      expect(msText('ultimo 17:52'), findsOneWidget);
      expect(msText('firmati (3 app)'), findsOneWidget);
    });

    testWidgets('search a setting and go to the section', (t) async {
      final (s, _) = adminState();
      await openAdmin(t, s, 'general');
      await t.enterText(msInput('Cerca un\'impostazione'), 'autosave');
      await t.pump();
      await t.tap(
        find.byWidgetPredicate((w) => w is MsListRow && w.title == 'Salvataggio automatico ogni'),
      );
      await settle(t);
      expect(documentTitle(t), 'Sessioni (Homelab)');
      expect(msText('1 server ha valori propri'), findsOneWidget);
    });

    testWidgets('leaving the section saves the draft', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'stats');
      await t.enterText(msInput('Sessioni conservate per server'), '60');
      await t.pump();
      await t.tap(find.bySemanticsLabel('Generale').first);
      await settle(t);
      expectPatch(api.patches.single, 'stats', {'sessionsKept': 60});
    });

    testWidgets('a value to correct stays, with the bar, in every section', (t) async {
      final (s, api) = adminState();
      await openAdmin(t, s, 'stats');
      final box = msInput('Sessioni conservate per server');
      await t.enterText(box, '5000');
      await t.pump();
      await t.tap(find.bySemanticsLabel('Generale').first);
      await settle(t);
      expect(find.byType(MsChangeBar), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Statistiche').first);
      await settle(t);
      expect(t.widget<MsTextInput>(box).controller!.text, '5000');
      expect(msText('Scrivi un numero da 1 a 1.000'), findsOneWidget);
      await t.tap(msButton('Annulla'));
      await settle(t);
      expect(find.byType(MsChangeBar), findsNothing);
      expect(t.widget<MsTextInput>(box).controller!.text, isNot('5000'));
      expect(api.patches, isEmpty);
    });

    testWidgets('leaving the area with a value to correct asks first', (t) async {
      final (s, api) = adminState();
      final box = msInput('Sessioni conservate per server');
      Uri url() => GoRouter.of(t.element(box)).routeInformationProvider.value.uri;
      await openAdmin(t, s, 'stats');
      expect(fakePlatform(s).asksBeforeClosing, isFalse);
      await t.enterText(box, '5000');
      await t.pump();
      expect(fakePlatform(s).asksBeforeClosing, isTrue);
      // more than once, also with the Back of the browser
      for (final leave in <Future<void> Function()>[
        () => t.tap(find.bySemanticsLabel('Download').first),
        () => t.tap(find.bySemanticsLabel('Download').first),
        () => t.binding.handlePushRoute('/'),
      ]) {
        await leave();
        await settle(t);
        expect(msText('Uscire da Admin?'), findsOneWidget);
        await t.tap(msButton('Resta'));
        await settle(t);
        expect(find.byType(MsDialog), findsNothing);
        expect(t.widget<MsTextInput>(box).controller!.text, '5000');
        expect(url().path, '/admin/stats');
      }
      await t.tap(find.bySemanticsLabel('Download').first);
      await settle(t);
      await t.tap(msButton('Esci'));
      await settle(t);
      expect(box, findsNothing);
      expect(documentTitle(t), contains('Download'));
      expect(find.byType(MsToast), findsNothing);
      expect(api.patches, isEmpty);
      expect(fakePlatform(s).asksBeforeClosing, isFalse);
    });

    testWidgets('from /admin too, and never where all is right', (t) async {
      final (s, _) = adminState();
      await pumpHub(t, s, location: '/admin');
      await settle(t);
      await t.enterText(msInput('Nome dell\'hub'), ' ');
      await t.pump();
      await t.tap(find.bySemanticsLabel('Download').first);
      await settle(t);
      expect(msText('Uscire da Admin?'), findsOneWidget);
      await t.tap(msButton('Resta'));
      await settle(t);
      await t.enterText(msInput('Nome dell\'hub'), 'Homelab');
      await t.pump();
      await t.tap(find.bySemanticsLabel('Download').first);
      await settle(t);
      expect(find.byType(MsDialog), findsNothing);
      expect(documentTitle(t), contains('Download'));
    });

    testWidgets('leaving the area saves, and a failure is still told', (t) async {
      final (s, api) = adminState();
      api.patchError = offline;
      await openAdmin(t, s, 'stats');
      await t.enterText(msInput('Sessioni conservate per server'), '60');
      await t.pump();
      await t.tap(find.bySemanticsLabel('Download').first);
      await settle(t);
      expectPatch(api.patches.single, 'stats', {'sessionsKept': 60});
      expect(
        find.byWidgetPredicate(
          (w) => w is MsToast && w.data.error && w.data.detail == 'Modifiche di Admin non salvate',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a failed save keeps the bar and says so', (t) async {
      final (s, api) = adminState();
      api.patchError = offline;
      await openAdmin(t, s, 'stats');
      await t.enterText(msInput('Sessioni conservate per server'), '60');
      await autosave(t);
      expect(msText('Salvataggio non riuscito.'), findsOneWidget);
      api.patchError = null;
      await t.tap(msButton('Salva e applica'));
      await settle(t);
      expect(find.byType(MsChangeBar), findsNothing);
      expectPatch(api.patches.last, 'stats', {'sessionsKept': 60});
    });

    testWidgets('phone: while searching the select names the results', (t) async {
      final (s, _) = adminState();
      await openAdmin(t, s, 'general', size: const Size(390, 2400));
      await t.enterText(msInput('Cerca un\'impostazione'), 'token');
      await t.pump();
      final select = t.widget<MsSelect<AdminSection?>>(find.byType(MsSelect<AdminSection?>));
      expect(select.options.singleWhere((o) => o.value == select.value).label, 'Risultati');
      await t.tap(find.byWidgetPredicate((w) => w is MsListRow && w.title == 'Token del bot'));
      await settle(t);
      expect(documentTitle(t), 'Telegram (Homelab)');
    });

    testWidgets('nothing overflows: narrow, 200 % text, long names', (t) async {
      final names = {'survival': 'Il server della compagnia con un nome lunghissimo'};
      for (final (w, scale) in [(390.0, 1.0), (320.0, 1.0), (390.0, 2.0), (1000.0, 2.0)]) {
        for (final sec in AdminSection.values) {
          final (s, _) = adminState();
          s.debugSet(
            spaces: [
              for (final sp in sampleSpaces())
                SpaceSummary.fromJson({...sp.toJson(), 'name': names[sp.id] ?? sp.name}),
            ],
          );
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          await openAdmin(t, s, sec.slug, size: Size(w, 1400));
          expect(t.takeException(), isNull, reason: '${sec.slug} at $w, text $scale');
          await t.pumpWidget(const SizedBox());
        }
      }
    });

    testWidgets('unreadable settings: error with Riprova', (t) async {
      final (s, api) = adminState();
      api.hubSettings = null;
      await openAdmin(t, s, 'general');
      expect(msText('Impossibile leggere le impostazioni'), findsOneWidget);
      api.hubSettings = sampleSettings();
      await t.tap(msButton('Riprova'));
      await settle(t);
      expect(msText('Nome dell\'hub'), findsOneWidget);
    });
  });

  group('golden', () {
    for (final sec in [
      'general',
      'members',
      'history',
      'sessions',
      'protection',
      'exclusions',
      'telegram',
      'stats',
      'system',
    ]) {
      testWidgets('golden: $sec', (t) async {
        final (s, _) = adminState();
        await expectHubGolden(
          t,
          'admin_$sec',
          s,
          location: '/admin/$sec',
          size: const Size(1280, 1500),
          prepare: settle,
        );
      });
    }

    testWidgets('golden: pending edit with Modificato and bottom bar', (t) async {
      final (s, _) = adminState();
      await expectHubGolden(
        t,
        'admin_pending',
        s,
        location: '/admin/sessions',
        size: const Size(1280, 1100),
        prepare: (t) async {
          await settle(t);
          await t.enterText(msInput('Salvataggio automatico ogni'), '10');
          await t.pump();
        },
      );
    });

    testWidgets('golden: phone, menu and General', (t) async {
      final (s, _) = adminState();
      await expectHubGolden(
        t,
        'admin_phone_menu',
        s,
        location: '/admin/general',
        size: const Size(390, 2000),
        prepare: settle,
      );
    });

    testWidgets('golden: phone, Telegram (long section)', (t) async {
      final (s, _) = adminState();
      await expectHubGolden(
        t,
        'admin_phone_telegram',
        s,
        location: '/admin/telegram',
        size: const Size(390, 4200),
        prepare: settle,
      );
    });
  });
}
