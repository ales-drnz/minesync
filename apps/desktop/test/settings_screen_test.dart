// Impostazioni: golden, preferenze salvate (tema, lingua, dimensione,
// notifiche), per server (memoria, spegnimento automatico, Java), limite
// di banda e ricerca.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/platform/platform.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:ms_l10n/ms_l10n.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support/app_harness.dart';
import 'support/finders.dart';

AppState _state({Map<String, Object?> prefs = const {}, SessionEnv session = const SessionEnv()}) {
  final dir = Directory.systemTemp.createTempSync('ms_settings');
  addTearDown(() => dir.deleteSync(recursive: true));
  final s = AppState(
    AppDeps(configDir: dir.path, platform: PlatformServices.inert(), session: session),
  );
  addTearDown(s.dispose);
  s.config
    ..hub = 'http://192.0.2.1:8084'
    ..prefs.addAll(prefs);
  s.debugSet(
    connection: Connection.online,
    hub: sampleHub(),
    latencyMs: 42,
    spaces: sampleSpaces(),
    route: const SettingsRoute(),
  );
  return s;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await _settle(t);
}

/// Lascia finire il salvataggio su disco (I/O vero) e ridisegna.
Future<void> _settle(WidgetTester t) async {
  // ogni passo della scrittura atomica riprende nella zona finta del test
  for (var i = 0; i < 12; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
}

void main() {
  setUpAll(loadFonts);

  testWidgets('golden', (t) async {
    await expectAppGolden(
      t,
      'settings',
      _state(prefs: {'server.survival.xmx': 6144}),
      size: const Size(1280, 2400),
    );
  });

  testWidgets('golden chiaro, abisso', (t) async {
    await expectAppGolden(
      t,
      'settings_light_abisso',
      _state(prefs: {'theme': 'light', 'palette': 'abisso'}),
      size: const Size(1280, 1100),
      dprs: const [1.0],
    );
  });

  testWidgets('una pagina per sezione: nome e sottotitolo in testa, pannello senza titolo', (
    t,
  ) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 1100));
    expect(msText('Hub'), findsWidgets);
    expect(msText('L\'hub a cui è collegato questo PC.'), findsOneWidget);
    expect(msText('Impostazioni'), findsNothing, reason: 'niente titolo fisso');
    expect(find.byWidgetPredicate((w) => w is MsPanel && w.title != null), findsNothing);
    await _tap(t, find.bySemanticsLabel('Rete').first);
    expect(
      msText('Quanta connessione usano i salvataggi e i download in anticipo.'),
      findsOneWidget,
    );
    expect(msText('Limite di banda per i caricamenti'), findsOneWidget);
    expect(msText('Connessione'), findsNothing);
    await _tap(t, find.bySemanticsLabel('Server').last);
    expect(msText('Cartella dei mondi'), findsOneWidget);
    expect(msText('Memoria predefinita'), findsOneWidget);
  });

  testWidgets('ogni riga di ogni pagina ha titolo e sottotitolo', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 1400));
    for (final page in ['Hub', 'Server', 'Aspetto', 'Avvio e finestra', 'Notifiche', 'Info']) {
      await t.tap(find.bySemanticsLabel(page).first);
      await t.pump();
      // la pagina Rete ha solo il gruppo del limite di banda (con la sua
      // spiegazione sotto il titolo)
      final rows = find.byType(MsSettingRow);
      for (final e in rows.evaluate()) {
        final r = e.widget as MsSettingRow;
        expect(r.description, isNotNull, reason: '$page: ${r.title}');
        expect(r.description, isNotEmpty, reason: '$page: ${r.title}');
      }
    }
  });

  testWidgets('controlli contro il bordo destro, il testo con tutto lo spazio', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 1100));
    await t.tap(find.bySemanticsLabel('Aspetto').first);
    await t.pump();
    final panel = t.getRect(find.byType(MsPanel).first);
    final g = PixelScope.of(t.element(find.byType(MsPanel).first));
    final controls = find.byWidgetPredicate((w) => w is MsSegmented || w is MsSwitch);
    expect(controls, findsWidgets);
    for (final e in controls.evaluate()) {
      final r = t.getRect(find.byWidget(e.widget));
      // il bordo interno del pannello (16) più il contorno del controllo
      expect(panel.right - r.right, lessThan(g.d(24)), reason: '${e.widget}');
      expect(r.left - panel.left, greaterThan(panel.width / 2), reason: '${e.widget}');
    }
  });

  testWidgets('golden: pagina Rete', (t) async {
    await expectAppGolden(
      t,
      'settings_network',
      _state(),
      size: const Size(1280, 860),
      dprs: const [1.0],
      prepare: (t) async {
        await t.tap(find.bySemanticsLabel('Rete').first);
        await t.pump();
      },
    );
  });

  testWidgets('tema, stile, dimensione e lingua si salvano subito', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 2400));
    await _tap(t, find.bySemanticsLabel('Aspetto').first);
    await _tap(t, find.bySemanticsLabel('Chiaro').first);
    await t.pump();
    expect(s.theme.brightness, Brightness.light);
    expect(s.config.prefs['theme'], 'light');
    await _tap(t, find.bySemanticsLabel('Abisso').first);
    await _tap(t, find.bySemanticsLabel('Grande').first);
    await t.pump();
    expect(s.theme.palette, MsPalette.abisso);
    expect(s.theme.sizeStep, 1);
    await _tap(t, find.bySemanticsLabel('English').first);
    await t.pump();
    expect(s.lang, Lang.en);
    expect(msText('Appearance'), findsWidgets);
    await _tap(t, find.bySemanticsLabel('Same as the system').first);
    await t.pump();
    expect(s.config.lang, isNull);
  });

  testWidgets('notifiche: ogni salvataggio spento di default, si accende', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 2400));
    expect(s.notifyPref('everySave'), isFalse);
    expect(s.notifyPref('sessionProblems'), isTrue);
    await _tap(t, find.bySemanticsLabel('Notifiche').first);
    await _tap(t, find.bySemanticsLabel(RegExp('^Ogni salvataggio sull\'hub')).last);
    await t.pump();
    expect(s.notifyPref('everySave'), isTrue);
  });

  testWidgets('limite di banda: velocità fissa', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 2400));
    await _tap(t, find.bySemanticsLabel('Rete').first);
    await _tap(t, find.bySemanticsLabel(RegExp('Velocità fissa')).first);
    await t.pump();
    expect(UploadLimit.fromPrefs(s.config.prefs).mode, UploadLimitMode.fixed);
    final kib = find.byWidgetPredicate((w) => w is EditableText && w.controller.text == '2048');
    await t.enterText(kib, '512');
    await _settle(t);
    expect(UploadLimit.fromPrefs(s.config.prefs).bytesPerSecond(null), 512 * 1024);
  });

  testWidgets('Server: cartella dei mondi con ~ e memoria predefinita dei server nuovi', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 1100));
    await _tap(t, find.bySemanticsLabel('Server').last);
    final field = find.descendant(
      of: find.byKey(const ValueKey('settings-worlds')),
      matching: find.byType(EditableText),
    );
    await t.enterText(field, '~/Mondi');
    await _settle(t);
    // il ~ diventa la cartella home, non una cartella chiamata «~»
    expect(s.worldsDir, isNot(startsWith('~')));
    expect(s.worldsDir, endsWith('Mondi'));
    await t.enterText(field, '');
    await _settle(t);
    expect(s.config.prefs.containsKey('worldsDir'), isFalse, reason: 'vuota: quella predefinita');
    expect(s.defaultMemoryGb, 6);
    // la preferenza vale subito; il file si scrive con I/O vero, che nel
    // tempo finto del test si lascia finire con _settle (un await diretto
    // non finirebbe mai)
    unawaited(s.setPref('defaultMemoryGb', 10));
    await _settle(t);
    expect(s.newServer.memoryGb, 10);
  });

  testWidgets('Rete: «Scarica in anticipo» si spegne e si riaccende', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 1100));
    await _tap(t, find.bySemanticsLabel('Rete').first);
    await _tap(t, find.bySemanticsLabel('Scarica in anticipo').last);
    expect(s.config.prefs['prefetch'], isFalse);
    await _tap(t, find.bySemanticsLabel('Scarica in anticipo').last);
    expect(s.config.prefs.containsKey('prefetch'), isFalse);
  });

  testWidgets('ricerca: restano solo le impostazioni che corrispondono', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 2400));
    await t.enterText(_searchField, 'banda');
    await t.pump();
    expect(find.text('Limite di banda per i caricamenti'), findsOneWidget);
    expect(find.text('Testo leggibile'), findsNothing);
    await t.enterText(_searchField, 'zzzz');
    await t.pump();
    expect(find.text('Nessuna impostazione corrisponde alla ricerca.'), findsOneWidget);
  });
}

/// Il campo di ricerca delle impostazioni.
final _searchField = find.descendant(
  of: find.byKey(const ValueKey('settings-search')),
  matching: find.byType(EditableText),
);
