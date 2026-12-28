// Settings: goldens, saved preferences (theme, language, size,
// notifications), per server (memory, automatic shutdown, Java), bandwidth
// limit and search.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/platform/platform.dart';
import 'package:minesync_desktop/src/screens/settings.dart';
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

/// Lets the save to disk (real I/O) finish and redraws.
Future<void> _settle(WidgetTester t) async {
  // each step of the atomic write resumes in the test's fake zone
  for (var i = 0; i < 12; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
}

void main() {
  setUpAll(loadFonts);

  testWidgets('golden', (t) async {
    await expectAppGolden(t, 'settings', _state(prefs: {'server.survival.xmx': 6144}));
  });

  testWidgets('light golden, abisso: Aspetto page', (t) async {
    await expectAppGolden(
      t,
      'settings_light_abisso',
      _state(prefs: {'theme': 'light', 'palette': 'abisso'}),
      prepare: (t) async {
        await t.tap(find.bySemanticsLabel('Aspetto').first);
        await t.pump();
      },
    );
  });

  testWidgets('golden, crimson: Aspetto page', (t) async {
    await expectAppGolden(
      t,
      'settings_crimson',
      _state(prefs: {'palette': 'crimson'}),
      prepare: (t) async {
        await t.tap(find.bySemanticsLabel('Aspetto').first);
        await t.pump();
      },
    );
  });

  test('a palette this version does not know is Prato', () {
    for (final p in ['warped', 7, null]) {
      expect(_state(prefs: {'palette': p}).theme.palette, MsPalette.prato, reason: '$p');
    }
  });

  testWidgets('one page per section: name and subtitle on top, panel without a title', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 1100));
    expect(msText('Hub'), findsWidgets);
    expect(msText('L\'hub a cui è collegato questo PC.'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(SettingsScreen), matching: msText('Impostazioni')),
      findsOneWidget,
    );
    expect(find.byType(MsSectionHead), findsNothing);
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

  testWidgets('every row of every page has a title and a subtitle', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 1400));
    for (final page in ['Hub', 'Server', 'Aspetto', 'Avvio e finestra', 'Notifiche', 'Info']) {
      await t.tap(find.bySemanticsLabel(page).first);
      await t.pump();
      // the Rete page has only the bandwidth limit group (with its
      // explanation under the title)
      final rows = find.byType(MsSettingRow);
      for (final e in rows.evaluate()) {
        final r = e.widget as MsSettingRow;
        expect(r.description, isNotNull, reason: '$page: ${r.title}');
        expect(r.description, isNotEmpty, reason: '$page: ${r.title}');
      }
    }
  });

  testWidgets('controls against the right edge, the text with all the space', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1440, 1100));
    await t.tap(find.bySemanticsLabel('Aspetto').first);
    await t.pump();
    final panel = t.getRect(find.byType(MsList).first);
    final g = PixelScope.of(t.element(find.byType(MsList).first));
    final controls = find.byWidgetPredicate((w) => w is MsSegmented || w is MsSwitch);
    expect(controls, findsWidgets);
    for (final e in controls.evaluate()) {
      final r = t.getRect(find.byWidget(e.widget));
      // the inner edge of the panel (16) plus the control outline
      expect(panel.right - r.right, lessThan(g.d(24)), reason: '${e.widget}');
      expect(r.left - panel.left, greaterThan(panel.width / 2), reason: '${e.widget}');
    }
  });

  testWidgets('golden: Rete page', (t) async {
    await expectAppGolden(
      t,
      'settings_network',
      _state(),
      size: const Size(1280, 860),
      prepare: (t) async {
        await t.tap(find.bySemanticsLabel('Rete').first);
        await t.pump();
      },
    );
  });

  testWidgets('theme, style, size and language are saved right away', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 2400));
    await _tap(t, find.bySemanticsLabel('Aspetto').first);
    await _tap(t, find.bySemanticsLabel('Chiaro').first);
    await t.pump();
    expect(s.theme.brightness, Brightness.light);
    expect(s.config.prefs['theme'], 'light');
    await _tap(t, find.bySemanticsLabel('Abisso').first);
    await _tap(t, find.byType(MsSelect<int>));
    await _tap(t, find.text('125%').last);
    await t.pump();
    expect(s.theme.palette, MsPalette.abisso);
    expect(s.theme.sizeStep, 1);
    await _tap(t, find.bySemanticsLabel('Crimson').first);
    expect(s.theme.palette, MsPalette.crimson);
    expect(s.config.prefs['palette'], 'crimson');
    await _tap(t, find.bySemanticsLabel('English').first);
    await t.pump();
    expect(s.lang, Lang.en);
    expect(msText('Appearance'), findsWidgets);
    await _tap(t, find.bySemanticsLabel('Same as the system').first);
    await t.pump();
    expect(s.config.lang, isNull);
  });

  testWidgets('the size row stays still while the size changes', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 700));
    await _tap(t, find.bySemanticsLabel('Aspetto').first);
    final select = find.byType(MsSelect<int>);
    await t.ensureVisible(select);
    await t.pump();
    final row = find.ancestor(of: select, matching: find.byType(MsSettingRow));
    final before = t.getTopLeft(row).dy;
    t.widget<MsSelect<int>>(select).onChanged!(2);
    await _settle(t);
    expect(s.theme.sizeStep, 2);
    expect(t.getTopLeft(row).dy, moreOrLessEquals(before, epsilon: 1));
  });

  testWidgets('notifications: every save off by default, it turns on', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 2400));
    expect(s.notifyPref('everySave'), isFalse);
    expect(s.notifyPref('sessionProblems'), isTrue);
    await _tap(t, find.bySemanticsLabel('Notifiche').first);
    await _tap(t, find.bySemanticsLabel(RegExp('^Ogni salvataggio sull\'hub')).last);
    await t.pump();
    expect(s.notifyPref('everySave'), isTrue);
  });

  testWidgets('bandwidth limit: fixed speed', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 2400));
    await _tap(t, find.bySemanticsLabel('Rete').first);
    await _tap(t, find.bySemanticsLabel(RegExp('Velocità fissa')).first);
    await t.pump();
    expect(UploadLimit.fromPrefs(s.config.prefs).mode, UploadLimitMode.fixed);
    expect(msText('Sempre la stessa velocità massima.'), findsOneWidget);
    final kib = find.byWidgetPredicate((w) => w is EditableText && w.controller.text == '2048');
    await t.enterText(kib, '512');
    await _settle(t);
    expect(UploadLimit.fromPrefs(s.config.prefs).bytesPerSecond(null), 512 * 1024);
  });

  testWidgets('Server: worlds folder with ~ and default memory of new servers', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 1100));
    await _tap(t, find.bySemanticsLabel('Server').last);
    final field = find.descendant(
      of: find.byKey(const ValueKey('settings-worlds')),
      matching: find.byType(EditableText),
    );
    await t.enterText(field, '~/Mondi');
    await _settle(t);
    // the ~ becomes the home folder, not a folder called «~»
    expect(s.worldsDir, isNot(startsWith('~')));
    expect(s.worldsDir, endsWith('Mondi'));
    await t.enterText(field, '');
    await _settle(t);
    expect(s.config.prefs.containsKey('worldsDir'), isFalse, reason: 'empty: the default one');
    expect(s.defaultMemoryGb, 6);
    // the preference applies right away; the file is written with real I/O,
    // which in the test's fake time is let finish with _settle (a direct
    // await would never finish)
    unawaited(s.setPref('defaultMemoryGb', 10));
    await _settle(t);
    expect(s.newServer.memoryGb, 10);
  });

  testWidgets('Rete: «Scarica in anticipo» turns off and on again', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 1100));
    await _tap(t, find.bySemanticsLabel('Rete').first);
    await _tap(t, find.bySemanticsLabel('Scarica in anticipo').last);
    expect(s.config.prefs['prefetch'], isFalse);
    await _tap(t, find.bySemanticsLabel('Scarica in anticipo').last);
    expect(s.config.prefs.containsKey('prefetch'), isFalse);
  });

  testWidgets('search: only the matching settings remain', (t) async {
    final s = _state();
    await pumpApp(t, s, size: const Size(1280, 2400));
    await t.enterText(_searchField, 'banda');
    await t.pump();
    expect(find.text('Limite di banda per i caricamenti'), findsOneWidget);
    expect(find.text('Testo leggibile'), findsNothing);
    await t.enterText(_searchField, 'zzzz');
    await t.pump();
    expect(find.text('Nessuna impostazione trovata'), findsOneWidget);
  });
}

/// The settings search field.
final _searchField = find.descendant(
  of: find.byKey(const ValueKey('settings-search')),
  matching: find.byType(EditableText),
);
