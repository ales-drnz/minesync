// What must not get lost: edits made while saving, what could not be read
// while the hub was out of reach, what is open when a save arrives or the page
// is left with the Back of the browser.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_hub_web/src/api/transport.dart';
import 'package:minesync_hub_web/src/l10n/l10n.dart';
import 'package:minesync_hub_web/src/pages/admin/admin_data.dart';
import 'package:minesync_hub_web/src/state/hub_state.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show ModRow, VersionRow;

import 'support/admin_fixtures.dart';
import 'support/harness.dart';
import 'support/server_fixtures.dart';
import 'support/server_helpers.dart';

const _phone = Size(390, 844);
const _desk = Size(1280, 2600);

/// Admin and server data, with saves that wait for [gate] and previews that
/// fail or wait.
class _Api extends AdminFakeApi {
  _Api() : super(hub: sampleHub(me: alice)) {
    addServerFixtures(this);
    details['avventura'] = avventuraDetails();
  }

  Completer<void>? gate;
  final previews = <int, Completer<GcPreview>>{};

  @override
  Future<HubSettings> patchSettings(String section, Map<String, Object?> fields) async {
    await gate?.future;
    return super.patchSettings(section, fields);
  }

  @override
  Future<GcPreview> gcPreview({String? space, int? keep, HistorySettings? history}) async {
    if (failWith != null) throw failWith!;
    return previews[keep]?.future ??
        await super.gcPreview(space: space, keep: keep, history: history);
  }
}

(HubState, _Api) _state() {
  final api = _Api();
  return (testState(api: api), api);
}

/// The hub answers again.
Future<void> _recover(WidgetTester t, HubState s, _Api api) async {
  api.failWith = null;
  s.debugSet(connection: HubConnection.online, hub: api.hubInfo, spaces: api.spaceList);
  await settle(t);
  await t.pump(const Duration(seconds: 1));
}

/// Survival with the versions from [head] down to 1.
void _versions(HubState s, _Api api, int head) {
  final proto = sampleHistory().first.toJson();
  api.history['survival'] = [
    for (var n = head; n > 0; n--)
      GenerationSummary.fromJson({...proto, 'n': n, 'parent': n - 1, 'digest': '$n'.padLeft(64)}),
  ];
  api.spaceList = [
    for (final sp in api.spaceList)
      if (sp.id == 'survival')
        SpaceSummary.fromJson({
          ...sp.toJson(),
          'head': {...sp.head!.toJson(), 'n': head, 'digest': '$head'.padLeft(64)},
        })
      else
        sp,
  ];
  s.debugSet(spaces: api.spaceList);
}

Finder _version(int n) => find.byWidgetPredicate((w) => w is VersionRow && w.version.n == n);
Finder _zipOf(int n) => msButtonSem('Scarica lo zip di #$n');

void main() {
  setUpAll(loadFonts);

  group('edits', () {
    for (final fails in [false, true]) {
      test('put back while the save is running${fails ? ', which fails' : ''}', () async {
        final (s, api) = _state();
        final d = AdminData(s, debounce: const Duration(milliseconds: 1));
        addTearDown(d.dispose);
        await d.load();
        api.gate = Completer();
        d.set('sessions', 'autostop', false);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(d.saving, isTrue);
        d.set('sessions', 'autostop', true);
        if (fails) api.patchError = offline;
        api.gate!.complete();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(d.value('sessions', 'autostop'), isTrue);
        expect(d.saved('sessions', 'autostop'), isTrue);
        expect(d.pending, 0);
        expect(api.patches.last.$2, {'autostop': !fails});
      });
    }

    testWidgets('the browser asks also while a save is pending', (t) async {
      final (s, _) = _state();
      await pumpHub(t, s, location: '/admin/stats', size: _desk);
      await settle(t);
      expect(fakePlatform(s).asksBeforeClosing, isFalse);
      await t.enterText(msInput('Sessioni conservate per server'), '60');
      await t.pump();
      expect(fakePlatform(s).asksBeforeClosing, isTrue);
      await t.pump(const Duration(milliseconds: 1300));
      await settle(t);
      expect(fakePlatform(s).asksBeforeClosing, isFalse);
    });

    testWidgets('minutes to correct go away with the automatic shutdown', (t) async {
      final (s, api) = _state();
      await pumpHub(t, s, location: '/admin/sessions', size: _desk);
      await settle(t);
      final box = msInput('minuti senza giocatori');
      await t.enterText(box, '0');
      await t.pump();
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is MsSwitch && w.semanticLabel == 'Arresta il server se resta vuoto',
        ),
      );
      await t.pump(const Duration(milliseconds: 1300));
      await settle(t);
      expect(find.byType(MsChangeBar), findsNothing);
      expect(t.widget<MsTextInput>(box).controller!.text, '30');
      expect(api.patches.single.$2, {'autostop': false});
    });
  });

  test('only a small save outlives the page', () {
    expect(outlivesPage('PATCH', '{"a":1}'), isTrue);
    expect(outlivesPage('PATCH', 'è' * 40000), isFalse);
    expect(outlivesPage('POST', '{}'), isFalse);
  });

  test('one and many: values to correct, versions deleted with a server', () {
    final it = WebStrings(Lang.it), en = WebStrings(Lang.en);
    expect(it.admin.toFix(1), startsWith('C\'è un valore'));
    expect(it.admin.toFix(2), startsWith('Ci sono 2 valori'));
    expect(en.admin.toFix(1), startsWith('One value needs'));
    expect(en.admin.toFix(3), startsWith('3 values need'));
    expect(it.server.admin.deleteText('Survival', 1, null), contains('con la sua unica versione'));
    expect(en.server.admin.deleteText('Survival', 1, null), contains('with its only version'));
  });

  testWidgets('the counter of the name follows what is typed', (t) async {
    final (s, _) = _state();
    await pumpHub(t, s, location: '/admin/general', size: _desk);
    await settle(t);
    final box = msInput('Nome dell\'hub');
    await t.enterText(box, '');
    await t.pump();
    expect(msTextContaining('0 di '), findsOneWidget);
  });

  group('the hub answers again', () {
    for (final (path, error) in [
      ('/admin/general', 'Impossibile leggere le impostazioni'),
      ('/admin/members', ''),
      ('/server/survival', 'Impossibile leggere questi dati'),
      ('/server/survival/players', 'Impossibile leggere questi dati'),
      ('/server/survival/mods', 'Impossibile leggere questi dati'),
      ('/server/survival/history', 'Impossibile leggere questi dati'),
      ('/server/survival/admin', 'Impossibile leggere questi dati'),
      ('/dl', ''),
    ]) {
      testWidgets('$path is read again by itself', (t) async {
        final (s, api) = _state();
        s.debugSet(connection: HubConnection.offline);
        api.failWith = offline;
        await pumpHub(t, s, location: path, size: _desk);
        await settle(t);
        final retry = msButton('Riprova');
        final before = retry.evaluate().length;
        if (error.isNotEmpty) expect(msText(error), findsWidgets);
        expect(before, greaterThan(1));
        await _recover(t, s, api);
        expect(retry, findsNothing);
      });
    }

    testWidgets('what was read is not read twice', (t) async {
      final (s, api) = _state();
      s.debugSet(connection: HubConnection.connecting);
      await pumpHub(t, s, location: '/server/survival/players', size: _desk);
      await settle(t);
      await _recover(t, s, api);
      expect(api.calls.where((c) => c.startsWith('players ')), hasLength(1));
      expect(api.calls.where((c) => c.startsWith('world ')), hasLength(1));
    });

    testWidgets('the cleanup counts again, also with its own Riprova', (t) async {
      final (s, api) = _state();
      api.failWith = offline;
      await pumpHub(t, s, location: '/admin/history', size: _desk);
      await settle(t);
      final clean = msButton('Pulisci tutti i server…');
      api.failWith = null;
      await t.pump(const Duration(seconds: 1));
      await settle(t);
      // the settings are to read again first
      if (clean.evaluate().isEmpty) await tapOn(t, msButton('Riprova'));
      expect(clean, findsOneWidget);

      api.failWith = offline;
      await t.enterText(msInput('Versioni da mantenere'), '10');
      await t.pump(const Duration(milliseconds: 500));
      await settle(t);
      expect(disabled(t, clean), isTrue);
      api.failWith = null;
      await tapOn(t, msButton('Riprova'));
      expect(disabled(t, clean), isFalse);
      expect(msButton('Riprova'), findsNothing);

      api.failWith = offline;
      await t.enterText(msInput('Versioni da mantenere'), '5');
      await t.pump(const Duration(milliseconds: 500));
      await settle(t);
      expect(disabled(t, clean), isTrue);
      s.debugSet(connection: HubConnection.offline);
      await _recover(t, s, api);
      expect(disabled(t, clean), isFalse);
    });
  });

  testWidgets('direct link to Admin: own values once the servers arrive', (t) async {
    final api = _Api();
    final s = HubState(HubDeps(api: api, platform: FakePlatform(), clock: () => testNow));
    addTearDown(s.dispose);
    await pumpHub(t, s, location: '/admin/sessions', size: _desk);
    await settle(t);
    await _recover(t, s, api);
    expect(msText('1 server'), findsOneWidget);
    expect(api.calls.where((c) => c == 'space avventura'), hasLength(1));
  });

  testWidgets('server cleanup: a late error of another number does not count', (t) async {
    final (s, api) = _state();
    await pumpHub(t, s, location: '/server/survival/admin', size: const Size(1280, 4000));
    await settle(t);
    final late_ = api.previews[7] = Completer();
    final box = msInput('Versioni da mantenere');
    await t.enterText(box, '7');
    await t.pump(const Duration(milliseconds: 400));
    await t.enterText(box, '8');
    await t.pump(const Duration(milliseconds: 400));
    await settle(t);
    late_.completeError(offline);
    await settle(t);
    expect(disabled(t, msButton('Pulisci Survival…')), isFalse);
    expect(msTextContaining('Hub non raggiungibile'), findsNothing);
  });

  group('what is open is in the address', () {
    testWidgets('a new save leaves the version open, and the pages read', (t) async {
      for (final size in [_phone, const Size(1280, 900)]) {
        final (s, api) = _state();
        _versions(s, api, 60);
        await pumpHub(t, s, location: '/server/survival/history', size: size);
        await settle(t);
        await tapOn(t, msButtonSem('Mostra le precedenti (${41 - 20})'));
        await tapOn(t, _version(25));
        expect(_zipOf(25), findsOneWidget);
        _versions(s, api, 61);
        await settle(t);
        expect(_zipOf(25), findsOneWidget);
        expect(_version(61).evaluate().length + _version(21).evaluate().length, isNot(1));
        await t.pumpWidget(const SizedBox());
      }
    });

    testWidgets('direct link to an old version', (t) async {
      final (s, api) = _state();
      _versions(s, api, 90);
      await pumpHub(t, s, location: '/server/survival/history?n=12', size: _phone);
      await settle(t);
      expect(_zipOf(12), findsOneWidget);
      // back to the list, which was not a step of the browser
      await tapOn(t, find.descendant(of: find.byType(MsBackButton), matching: msButton('Storia')));
      expect(_zipOf(12), findsNothing);
      expect(_version(90), findsOneWidget);
    });

    testWidgets('a version that is gone: the list', (t) async {
      final (s, _) = _state();
      await pumpHub(t, s, location: '/server/survival/history?n=38', size: _phone);
      await settle(t);
      expect(_version(41), findsOneWidget);
      expect(find.byType(MsBackButton), findsOneWidget);
    });

    testWidgets('phone: Back closes a mod and a version, without empty steps', (t) async {
      for (final (tab, row) in [('mods', find.byType(ModRow).first), ('history', _version(40))]) {
        final (s, _) = _state();
        final list = '/server/survival/$tab';
        final browser = await pumpHub(t, s, location: '/', size: _phone);
        await settle(t);
        await t.binding.handlePushRoute(list);
        await settle(t);
        final steps = browser.steps.length;
        final inPage = find.byType(MsBackButton);
        for (var i = 0; i < 2; i++) {
          await tapOn(t, row);
          expect(browser.address, startsWith('$list?'));
          expect(browser.steps, hasLength(steps + 1));
          expect(inPage, findsNWidgets(2));
          // once with the browser, once with the button of the page
          if (i == 0) {
            await browser.back();
          } else {
            await tapOn(t, find.descendant(of: inPage.last, matching: find.byType(MsButton)));
          }
          await settle(t);
          expect(browser.address, list);
          expect(inPage, findsOneWidget);
          expect(row, findsOneWidget);
        }
        await t.pumpWidget(const SizedBox());
      }
    });

    testWidgets('beside the list a choice adds no step', (t) async {
      final (s, _) = _state();
      final browser = await pumpHub(t, s, location: '/server/survival/mods', size: _desk);
      await settle(t);
      final steps = browser.steps.length;
      for (final i in [1, 2, 0]) {
        await tapOn(t, find.byType(ModRow).at(i));
        expect(browser.address, startsWith('/server/survival/mods?mod='));
      }
      expect(browser.steps, hasLength(steps));
      await tapOn(t, msButtonSem('Chiudi il dettaglio'));
      expect(browser.address, '/server/survival/mods');
      expect(browser.steps, hasLength(steps));
      expect(msButtonSem('Chiudi il dettaglio'), findsNothing);
    });
  });

  testWidgets('Back closes the dialog with the page it is on', (t) async {
    final (s, api) = _state();
    final browser = await pumpHub(t, s, size: const Size(1280, 4000));
    await t.binding.handlePushRoute('/server/creativo/admin');
    await settle(t);
    await tapOn(t, msButton('Elimina Creativo…'));
    expect(find.byType(MsDialog), findsOneWidget);
    await t.binding.handlePushRoute('/dl');
    await settle(t);
    expect(find.byType(MsDialog), findsNothing);
    expect(documentTitle(t), contains('Download'));
    expect(browser.address, isNotEmpty);
    expect(api.calls.where((c) => c.startsWith('deleteSpace')), isEmpty);
  });

  testWidgets('Admin menu: no word is broken by its figure', (t) async {
    for (final lang in Lang.values) {
      for (final (width, scale) in [(1000.0, 1.0), (1211.0, 1.0), (1211.0, 1.3), (1280.0, 1.0)]) {
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        for (final state in TelegramState.values) {
          final (s, api) = _state();
          s.setLang(lang);
          api.telegramStatus = sampleTelegram(state: state);
          await pumpHub(t, s, location: '/admin/general', size: Size(width, 900));
          await settle(t);
          final labels = find.descendant(of: find.byType(MsNavItem), matching: find.byType(Text));
          expect(labels, findsWidgets);
          for (final e in labels.evaluate()) {
            final w = e.widget as Text;
            final box = e.renderObject! as RenderBox;
            expect(
              box.size.width + .5,
              greaterThanOrEqualTo(
                w.overflow == TextOverflow.ellipsis && w.maxLines == 1
                    ? 0
                    : box.getMinIntrinsicWidth(double.infinity),
              ),
              reason: '${w.data} at $width, text $scale, $lang, $state',
            );
          }
          await t.pumpWidget(const SizedBox());
        }
      }
    }
  });

  testWidgets('the bar of the changes leaves room for the page', (t) async {
    for (final size in const [Size(390, 700), Size(320, 568), Size(844, 390), Size(1280, 720)]) {
      for (final scale in [1.0, 1.3, 1.5, 2.0]) {
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final (s, _) = _state();
        await pumpHub(t, s, location: '/admin/stats', size: size);
        await settle(t);
        final box = msInput('Sessioni conservate per server');
        await t.ensureVisible(box);
        await t.enterText(box, '5000');
        await settle(t);
        final why = '$size, text $scale';
        expect(t.takeException(), isNull, reason: why);
        final page = t.getSize(find.byType(SingleChildScrollView).first).height;
        expect(page, greaterThan(size.height / 4), reason: why);
        for (final b in ['Annulla', 'Salva e applica']) {
          await t.ensureVisible(msButton(b));
          await t.pump();
          expect(t.getRect(msButton(b)).bottom, lessThanOrEqualTo(size.height), reason: why);
        }
        await tapOn(t, msButton('Annulla'));
        expect(find.byType(MsChangeBar), findsNothing, reason: why);
        await t.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('Telegram: how to find the chat also when the search is refused', (t) async {
    final (s, api) = _state();
    await pumpHub(t, s, location: '/admin/telegram', size: const Size(1280, 4000));
    await settle(t);
    api.chatsError = const ApiError(ErrorCode.badRequest, 'no token');
    await tapOn(t, msButton('Trova chat'));
    expect(msText('1. Aggiungi il bot al gruppo.'), findsWidgets);
    api.chatsError = offline;
    await tapOn(t, msButton('Trova chat'));
    expect(msText('1. Aggiungi il bot al gruppo.'), findsNothing);
  });
}
