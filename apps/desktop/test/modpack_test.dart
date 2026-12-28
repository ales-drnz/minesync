// Mods tab and player pack: list with sides and states, updates (also
// blocked), search, changes bar (free, in game, Modrinth down), version
// change with the check, player pack (old, Prism missing, vanilla), dialogs
// and goldens.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/l10n/l10n.dart';
import 'package:minesync_desktop/src/screens/lazy_rows.dart';
import 'package:minesync_desktop/src/screens/modpack/apply_dialogs.dart';
import 'package:minesync_desktop/src/screens/modpack/installed_list.dart';
import 'package:minesync_desktop/src/screens/modpack/mod_detail.dart';
import 'package:minesync_desktop/src/screens/modpack/mod_dialogs.dart';
import 'package:minesync_desktop/src/screens/modpack/mod_labels.dart';
import 'package:minesync_desktop/src/screens/modpack/retarget_dialog.dart';
import 'package:minesync_desktop/src/screens/modpack/search_tab.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:minesync_desktop/src/state/space_types.dart';
import 'package:ms_minecraft/ms_minecraft.dart' show ServerLayout;
import 'package:ms_modpack/io.dart' show ModIncompat, ModsIncompatible;
import 'package:ms_modpack/ms_modpack.dart';
import 'package:minesync_desktop/src/shell/sidebar.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show ModRow;

import 'home_test.dart' show homeSpaces;
import 'home_test.dart' show savingSpaces;
import 'support/app_harness.dart';
import 'support/finders.dart';
import 'support/modpack_fakes.dart';
import 'support/rebuilds.dart';

PackMod mod(
  String name, {
  String? project,
  String version = '1.0.0',
  PackSide side = PackSide.both,
  bool optional = false,
  bool disabled = false,
  bool manual = false,
  bool auto = false,
  List<String> requires = const [],
  String? file,
}) {
  final f = file ?? '${name.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '-')}-$version.jar';
  final b = fakeJar(f);
  final pid =
      project ??
      name.toUpperCase().replaceAll(RegExp('[^A-Z]'), '').padRight(8, 'X').substring(0, 8);
  return PackMod(
    path: 'mods/$f',
    name: manual ? null : name,
    sha1: sha1Of(b),
    sha512: sha512Of(b),
    size: 1 << 20,
    side: side,
    optional: optional,
    disabled: disabled,
    auto: auto,
    source: manual ? PackSource.manual : PackSource.modrinth,
    projectId: manual ? null : pid,
    versionId: manual
        ? null
        : '${pid.substring(0, 4)}V${version.replaceAll('.', '')}'.padRight(8, '0').substring(0, 8),
    versionNumber: manual ? null : version,
    requires: requires,
    downloads: manual ? const [] : ['https://cdn.modrinth.com/data/$pid/versions/x/$f'],
  );
}

final fabricApi = mod('Fabric API', project: 'P7dR8mSH', version: '0.116.6', auto: true);
final create = mod('Create', version: '6.0.6', requires: ['P7dR8mSH']);
final sodium = mod('Sodium', version: '0.6.13', side: PackSide.client, optional: true);
final iris = mod('Iris Shaders', version: '1.8.8', side: PackSide.client, optional: true);
final lithium = mod('Lithium', version: '0.15.0');
final jade = mod('Jade', version: '15.10.0', requires: ['P7dR8mSH']);
final chunky = mod('Chunky', version: '1.4.27', side: PackSide.server);
final xaero = mod('Xaeros Minimap', version: '25.2.10', side: PackSide.client);
final tweaks = mod(
  'survival-tweaks',
  manual: true,
  side: PackSide.server,
  file: 'survival-tweaks.jar',
);

Pack basePack({String? name}) => Pack(
  name: name ?? (readmeNames ? 'Creative' : 'Creativo'),
  mcVersion: '1.21.1',
  loader: Loader.fabric,
  loaderVersion: '0.16.14',
  mods: [fabricApi, create, sodium, iris, lithium, jade, chunky, xaero, tweaks],
);

Pack draftPack(Pack b) {
  final farmers = mod('Farmers Delight Refabricated', version: '3.2.3');
  return b.withMods([
    farmers,
    b.byKey(lithium.key)!.copyWith(versionId: 'LITHV151', versionNumber: '0.15.1'),
    b.byKey(xaero.key)!.copyWith(disabled: true),
  ]);
}

MrVersion mrv(String project, String number, {String id = 'NEWVER01'}) => MrVersion(
  id: id,
  projectId: project,
  versionNumber: number,
  name: number,
  versionType: MrVersionType.release,
  gameVersions: const ['1.21.1'],
  loaders: const ['fabric'],
  featured: false,
  datePublished: 0,
  files: const [],
  dependencies: const [],
);

List<UpdateCheck> sampleUpdates(Pack b) => [
  UpdateCheck(
    mod: b.byKey(create.key)!,
    status: UpdateStatus.available,
    latest: mrv(create.projectId!, '6.0.8'),
  ),
  UpdateCheck(
    mod: b.byKey(jade.key)!,
    status: UpdateStatus.available,
    latest: mrv(jade.projectId!, '15.10.2'),
  ),
  UpdateCheck(
    mod: b.byKey(iris.key)!,
    status: UpdateStatus.blocked,
    latest: mrv(iris.projectId!, '1.9.0'),
    blockers: [
      Blocker(
        BlockReason.dependencyIncompatible,
        projectId: iris.projectId!,
        otherProjectId: sodium.projectId,
        gameVersions: const ['1.21.4'],
      ),
    ],
  ),
];

MrSearchHit hit(
  String id,
  String title, {
  List<String> cats = const ['fabric'],
  String author = 'someone',
}) => MrSearchHit.fromJson(hitJson(id, title: title, categories: cats, author: author));

const _layout = LocalScan(
  exists: true,
  layout: ServerLayout(
    workDir: '/tmp/mondi/creativo',
    label: 'Fabric',
    loader: 'fabric',
    loaderVersion: '0.16.14',
    mcVersion: '1.21.1',
  ),
);

/// App state on the Mods tab of [space] with the pack ready.
AppState modState({
  String space = 'creativo',
  bool client = false,
  bool dirty = true,
  bool modrinthDown = false,
  bool search = true,
  ApplyState? apply,
  bool? prism = true,
  ClientInstall? installed,
  Pack? pack,
  bool packIsNew = false,
}) => testState(
  setup: (s) {
    s.debugSet(
      spaces: homeSpaces(),
      route: ModpackRoute(space, client: client),
    );
    s.config.links[space] = '/tmp/mondi/$space';
    if (installed != null) s.config.prefs['modpack.client.$space'] = installed.toJson();
    final head = s.space(space)!.headN;
    s.spaceState(space).debugSet(baseN: head, scan: _layout);
    final b = pack ?? basePack(name: s.space(space)!.name);
    s
        .modpack(space)
        .debugSet(
          phase: PackPhase.ready,
          base: b,
          draft: dirty ? draftPack(b) : b,
          updates: pack == null ? sampleUpdates(b) : const [],
          updatesAt: DateTime.utc(2026, 11, 22, 17, 59),
          modrinthDown: modrinthDown,
          lastAttempt: DateTime.utc(2026, 11, 22, 18, 3),
          query: search ? 'waystones' : null,
          results: search && !modrinthDown
              ? [
                  SearchHitView(hit('WAYSTONE', 'Waystones', author: 'BlayTheNinth'), fits: true),
                  SearchHitView(hit('FABWAYST', 'Fabric Waystones'), fits: true),
                  SearchHitView(hit('BALMBALM', 'Balm'), fits: true, installed: true),
                  SearchHitView(
                    hit('MEKANISM', 'Mekanism', cats: const ['neoforge']),
                    fits: false,
                    loaders: const ['neoforge'],
                  ),
                ]
              : const [],
          applyState: apply,
          prismFound: prism,
          packIsNew: packIsNew,
        );
  },
);

const _big = Size(1280, 1500);

/// Too narrow for the detail beside the list.
const _narrow = Size(900, 1500);

/// Rows that say where the mod is needed.
Finder _side(PackSide side) => find.byWidgetPredicate(
  (w) => w is ModRow && w.side == side.name,
  description: 'mods for $side',
);

/// Opens the detail of [name] from its row.
Future<void> _open(WidgetTester t, String name) async {
  final row = find.descendant(
    of: find.byType(InstalledPanel),
    matching: find.byWidgetPredicate((w) => w is ModRow && w.name == name),
  );
  await t.ensureVisible(row);
  await t.pump();
  await t.tap(find.descendant(of: row, matching: msText(name)));
  await t.pump(const Duration(milliseconds: 400));
}

/// The bar with [n] changes.
Finder _changes(int n) =>
    find.byWidgetPredicate((w) => w is MsChangeBar && w.count == n, description: '$n changes');

void main() {
  setUpAll(loadFonts);
  tearDown(() => RetargetDialog.debugReport = null);

  test('apply stopped by a mod that asks for a newer loader: the message says so', () {
    final e = ModsIncompatible([
      ModIncompat(mod('CobbleFurnies', version: '1.2.1'), 'fabricloader', '>=0.20.1', '0.19.5'),
    ]);
    expect(
      AppStrings(Lang.it).modpack.applyFailedText('incompatible', e),
      'CobbleFurnies 1.2.1 richiede Fabric Loader 0.20.1 o successivo: sul server c\'è 0.19.5. '
      'La cartella non è cambiata: togli quella modifica dall\'elenco o cambia versione del server.',
    );
    expect(
      AppStrings(Lang.en).modpack.applyFailedText('incompatible', e),
      startsWith('CobbleFurnies 1.2.1 needs Fabric Loader 0.20.1 or later: the server has 0.19.5.'),
    );
  });

  testWidgets('list: sides, manual additions, new ones and in the changes; server tabs', (t) async {
    await pumpApp(t, modState(), size: _big);
    expect(msTextContaining('gen #'), findsNothing);
    // a single way to add: the Modrinth panel with the separate file
    expect(msButton('Da file…'), findsOneWidget);
    expect(msButton('Pacchetto per i giocatori'), findsNothing);
    // filters: all, the two side exceptions, disabled
    final filters = t.widget<MsSegmented<ModFilter>>(find.byType(MsSegmented<ModFilter>));
    expect(filters.segments.map((s) => s.label), [
      'Tutte',
      'Solo server',
      'Solo giocatori',
      'Disattivate',
    ]);
    expect(filters.segments[1].count, '2');
    expect(filters.segments[2].count, '3');
    // «Server and players» is the normal case: only the exceptions say it
    expect(msText('1.4.27, solo server'), findsOneWidget);
    expect(_side(PackSide.server), findsNWidgets(2));
    expect(_side(PackSide.client), findsNWidgets(3));
    expect(msText('Farmers Delight Refabricated'), findsWidgets);
    // version and state in the row
    expect(msText('3.2.3, nuova'), findsOneWidget);
    expect(msTextContaining('aggiunta a mano'), findsOneWidget);
    expect(msTextContaining('richiesta da 2 mod'), findsOneWidget);
    // in the bar the first changes, the others counted
    expect(
      msText(
        'Farmers Delight Refabricated 3.2.3 aggiunta, Lithium dalla 0.15.0 alla 0.15.1 e un\'altra',
      ),
      findsOneWidget,
    );
    expect(_changes(3), findsOneWidget);
    expect(msButton('Applica e carica…'), findsOneWidget);
    // version and loader on top as flat labels
    expect(msMeta(['Creativo', 'Minecraft 1.21.1', 'Fabric 0.16.14']), findsOneWidget);
  });

  testWidgets('narrow window: header and changes bar wrap without overflowing', (t) async {
    for (final space in ['creativo', 'survival']) {
      await pumpApp(t, modState(space: space), size: const Size(700, 900));
      expect(t.takeException(), isNull);
      expect(_changes(3), findsOneWidget);
    }
  });

  testWidgets('changes bar: one main button beside «Scarta», changes under the count', (t) async {
    for (final w in [1280.0, 1440.0]) {
      await pumpApp(t, modState(space: 'survival'), size: Size(w, 900));
      final buttons = find.descendant(of: _changes(3), matching: find.byType(MsButton));
      expect(t.widgetList<MsButton>(buttons).map((b) => b.label), ['Scarta', 'Applica e carica…']);
      final discard = t.getRect(msButton('Scarta'));
      final apply = t.getRect(msButton('Applica e carica…'));
      expect(apply.top, discard.top, reason: 'width $w');
      expect(discard.right, lessThan(apply.left));
      final count = t.getRect(msText('modifiche da applicare'));
      final text = t.widget<MsChangeBar>(_changes(3)).text!;
      expect(text, contains('bob sta giocando: le modifiche aspettano'));
      final lines = t.getRect(msText(text));
      expect(lines.top, greaterThan(count.bottom - 1), reason: 'changes under the count');
    }
  });

  testWidgets('filters all in sight, and the controls on the line of the mod', (t) async {
    for (final (w, lang) in [
      for (final w in [1024.0, 1280.0, 1440.0])
        for (final l in Lang.values) (w, l),
    ]) {
      final s = modState(dirty: false, search: false);
      s.config.lang = lang.name;
      await pumpApp(t, s, size: Size(w, 1500));
      final panel = t.getRect(find.byType(InstalledPanel));
      final filters = find.byType(MsSegmented<ModFilter>);
      for (final f in ModFilter.values) {
        final label = t.getRect(
          find.descendant(of: filters, matching: msText(f.label(AppStrings(lang).modpack))),
        );
        expect(label.left, greaterThanOrEqualTo(panel.left), reason: '$f at $w in $lang');
        expect(label.right, lessThanOrEqualTo(panel.right), reason: '$f at $w in $lang');
      }
      final row = find.byWidgetPredicate((w) => w is ModRow && w.name == 'Create');
      final name = t.getRect(find.descendant(of: row, matching: msText('Create')));
      final off = t.getRect(find.descendant(of: row, matching: find.byType(MsSwitch)));
      expect(off.left, greaterThan(name.right));
      expect(off.top, lessThan(name.bottom), reason: 'at $w in $lang');
    }
  });

  testWidgets('«Solo server» filter: only the mods players do not download', (t) async {
    await pumpApp(t, modState(dirty: false, search: false), size: _big);
    t.widget<MsSegmented<ModFilter>>(find.byType(MsSegmented<ModFilter>)).onChanged!(
      ModFilter.server,
    );
    await t.pump();
    expect(msText('Chunky'), findsOneWidget);
    expect(msText('survival-tweaks'), findsOneWidget);
    expect(msText('Lithium'), findsNothing);
    expect(msText('Sodium'), findsNothing);
  });

  testWidgets('detail: beside the list where there is room, in place of the search', (t) async {
    final s = modState(dirty: false, search: false);
    await pumpApp(t, s, size: _big);
    expect(find.byType(SearchPanel), findsOneWidget);
    await _open(t, 'Chunky');
    expect(find.byType(MsDialog), findsNothing);
    expect(find.byType(SearchPanel), findsNothing);
    final pane = find.byType(ModDetailPane);
    expect(find.descendant(of: pane, matching: msText('chunky-1.4.27.jar')), findsOneWidget);
    expect(t.getRect(pane).left, greaterThan(t.getRect(find.byType(InstalledPanel)).right));
    // another row takes its place
    await _open(t, 'Lithium');
    expect(find.descendant(of: pane, matching: msText('lithium-0.15.0.jar')), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(pane, findsNothing);
    expect(find.byType(SearchPanel), findsOneWidget);
    // the mod leaves the list: so does its detail
    await _open(t, 'Sodium');
    await t.tap(find.descendant(of: pane, matching: msButton('Rimuovi…')));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(msButton('Rimuovi Sodium'));
    await t.pump(const Duration(milliseconds: 400));
    expect(pane, findsNothing);
    expect(find.byType(SearchPanel), findsOneWidget);
  });

  testWidgets('detail: a dialog in a narrow window, Esc closes', (t) async {
    final s = modState(dirty: false, search: false);
    await pumpApp(t, s, size: _narrow);
    await _open(t, 'Chunky');
    expect(find.byType(MsDialog), findsOneWidget);
    expect(msText('Chunky'), findsWidgets);
    expect(msText(RegExp(r'^Modrinth, 1[,.]?0? MB$')), findsOneWidget);
    expect(msButton('Apri su Modrinth'), findsOneWidget);
    expect(msText('Le modifiche vanno nell\'elenco da applicare.'), findsOneWidget);
    // selector with the side icons, in the order server · both · players
    final side = t.widget<MsSegmented<PackSide>>(find.byType(MsSegmented<PackSide>));
    expect(side.segments.map((s) => s.label), ['Server', 'Server e giocatori', 'Giocatori']);
    expect(side.segments.every((s) => s.icon != null), isTrue);
    expect(msText('resta solo sul server'), findsOneWidget);
    // the changes show up right away in the dialog
    side.onChanged!(PackSide.both);
    await t.pump();
    expect(s.modpack('creativo').draft!.byKey(chunky.key)!.side, PackSide.both);
    expect(msText('incluso anche nel pacchetto per i giocatori'), findsOneWidget);
    t.widget<MsSegmented<PackSide>>(find.byType(MsSegmented<PackSide>)).onChanged!(PackSide.client);
    await t.pump();
    // players only: not «anche», it does not go on the server
    expect(msText('solo nel pacchetto per i giocatori, non sul server'), findsOneWidget);
    t.widget<MsSegmented<PackSide>>(find.byType(MsSegmented<PackSide>)).onChanged!(PackSide.both);
    await t.pump();
    expect(
      t.widget<MsSegmented<PackSide>>(find.byType(MsSegmented<PackSide>)).value,
      PackSide.both,
    );
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(MsDialog), findsNothing);
    await _open(t, 'Lithium');
    expect(find.byType(MsDialog), findsOneWidget);
    expect(find.descendant(of: find.byType(MsDialog), matching: msText('0.15.0')), findsOneWidget);
    await t.tap(msButton('Chiudi'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(MsDialog), findsNothing);
  });

  testWidgets('detail: «Rimuovi…» closes the detail before asking for confirmation', (t) async {
    final s = modState(dirty: false, search: false);
    await pumpApp(t, s, size: _narrow);
    await _open(t, 'Fabric API');
    await t.tap(msButton('Rimuovi…'));
    await t.pump(const Duration(milliseconds: 400));
    // never two dialogs on top of each other
    expect(find.byType(MsDialog), findsOneWidget);
    expect(msText('Rimuovere Fabric API?'), findsOneWidget);
    await t.tap(msButton('Rimuovi Fabric API e 2 mod'));
    await t.pump(const Duration(milliseconds: 400));
    expect(s.modpack('creativo').draft!.byKey(fabricApi.key), isNull);
    expect(find.byType(MsDialog), findsNothing);
  });

  testWidgets('detail: closes by itself if the mod disappears', (t) async {
    final s = modState(search: false);
    await pumpApp(t, s, size: _narrow);
    await _open(t, 'Farmers Delight Refabricated');
    expect(find.byType(MsDialog), findsOneWidget);
    s.modpack('creativo').discard();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(MsDialog), findsNothing);
  });

  testWidgets('in game: read-only detail for side and removal', (t) async {
    await pumpApp(t, modState(space: 'survival', search: false), size: _big);
    await _open(t, 'Chunky');
    expect(t.widget<MsSegmented<PackSide>>(find.byType(MsSegmented<PackSide>)).onChanged, isNull);
    expect(t.widget<MsButton>(msButton('Rimuovi…')).onPressed, isNull);
  });

  testWidgets('updates: «Aggiorna tutte» and «Perché?» for the blocked one', (t) async {
    final s = modState(dirty: false);
    await pumpApp(t, s, size: _big);
    expect(msButton('Aggiorna tutte (2)'), findsOneWidget);
    await t.tap(msButton('Motivo'));
    await t.pump(const Duration(milliseconds: 400));
    expect(msText('Iris Shaders 1.9.0 non si può installare'), findsOneWidget);
    await t.tap(msButton('Nascondi l\'aggiornamento'));
    await t.pump(const Duration(milliseconds: 400));
    expect(s.modpack('creativo').draft!.byKey(iris.key)!.pinned, isTrue);
  });

  testWidgets('turning off and removing: removal with the dependents dialog', (t) async {
    final s = modState(dirty: false, search: false);
    await pumpApp(t, s, size: _big);
    final mp = s.modpack('creativo');
    await t.tap(find.bySemanticsLabel('Rimuovi: Fabric API'));
    await t.pump(const Duration(milliseconds: 400));
    expect(msText('Rimuovere Fabric API?'), findsOneWidget);
    await t.tap(msButton('Rimuovi Fabric API e 2 mod'));
    await t.pump(const Duration(milliseconds: 400));
    expect(mp.draft!.byKey(create.key), isNull);
    expect(mp.changes!.removed, hasLength(3));
  });

  testWidgets('in game: switches off, Applica refused with the queue option', (t) async {
    final s = modState(space: 'survival');
    await pumpApp(t, s, size: _big);
    expect(msText('bob sta giocando: le mod sono in sola lettura'), findsOneWidget);
    await t.ensureVisible(msButton('Applica e carica…'));
    await t.tap(msButton('Applica e carica…'));
    await t.pump(const Duration(milliseconds: 400));
    expect(msText('bob sta giocando su Survival'), findsOneWidget);
    await t.tap(msButton('Attendi'));
    await t.pump(const Duration(milliseconds: 400));
    expect(s.modpack('survival').queued, isTrue);
    expect(msButton('Togli dalla coda'), findsOneWidget);
  });

  testWidgets('apply in progress: no «sta giocando» notice for one\'s own lock', (t) async {
    // survival is held by bob in the test data: here the applier holds it
    final s = modState(space: 'survival', apply: const Applying('upload'));
    await pumpApp(t, s, size: _big);
    expect(s.modpack('survival').locked, isTrue);
    expect(msTextContaining('sta giocando: le mod sono in sola lettura'), findsNothing);
  });

  testWidgets('free: Applica asks for confirmation with the summary', (t) async {
    await pumpApp(t, modState(), size: _big);
    await t.ensureVisible(msButton('Applica e carica…'));
    await t.tap(msButton('Applica e carica…'));
    await t.pump(const Duration(milliseconds: 400));
    expect(msText('Caricare le modifiche sull\'hub?'), findsOneWidget);
    expect(
      msText('Valgono per tutti: chi gioca Creativo da adesso trova le mod nuove.'),
      findsOneWidget,
    );
    expect(msText('Lithium dalla 0.15.0 alla 0.15.1'), findsWidgets);
  });

  testWidgets('loader change: dangerous confirmation before removing the mods', (t) async {
    final s = modState(dirty: false, search: false);
    final b = s.modpack('creativo').base!;
    RetargetDialog.debugReport = _report(b);
    await pumpApp(t, s, size: _big);
    await t.tap(msButton('Cambia versione o loader…'));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(msButton('Cambia e rimuovi 2 mod…'));
    await t.pump(const Duration(milliseconds: 400));
    expect(msText('Passare Creativo a NeoForge?'), findsOneWidget);
    await t.tap(msButton('Passa a NeoForge'));
    await t.pump(const Duration(milliseconds: 400));
    expect(s.modpack('creativo').draft!.loader, Loader.neoforge);
  });

  testWidgets('player pack: optional for this PC, Prism, profile', (t) async {
    final s = modState(
      client: true,
      dirty: false,
      installed: const ClientInstall(target: 'prism', n: 54),
    );
    await pumpApp(t, s, size: _big);
    expect(t.widget<MsSegmented<bool>>(find.byType(MsSegmented<bool>).first).value, isTrue);
    expect(
      msText('Il tuo pacchetto in Prism Launcher è alla #54, il server alla #57'),
      findsOneWidget,
    );
    expect(msText('Sodium'), findsOneWidget);
    // here too only the side exceptions
    expect(_side(PackSide.client), findsWidgets);
    expect(_side(PackSide.server), findsWidgets);
    final box = find.byWidgetPredicate((w) => w is MsCheckbox && w.label == 'Iris Shaders').first;
    await t.ensureVisible(box);
    await t.pump();
    await t.tap(box);
    await t.pump();
    expect(s.modpack('creativo').chosenOptional, isNot(contains(iris.key)));
  });

  testWidgets('pack not created yet: back to the server mods', (t) async {
    final s = modState(client: true, dirty: false, packIsNew: true);
    await pumpApp(t, s, size: _big);
    expect(msText('Ancora nessun pacchetto'), findsOneWidget);
    expect(msText('Applica una volta le mod del server per crearlo.'), findsOneWidget);
    await t.tap(msButton('Vai alle mod del server'));
    await t.pump();
    expect(s.route, const ModpackRoute('creativo'));
  });

  testWidgets('first time: notice only for the mods not found, no internal files', (t) async {
    final s = modState(dirty: false, search: false, packIsNew: true);
    await pumpApp(t, s, size: _big);
    // no longer a notice on top: a row under the «Installed» filters
    expect(msText('Le mod non trovate su Modrinth restano come sono.'), findsOneWidget);
    expect(find.byType(MsAlert), findsNothing);
    expect(msTextContaining('minesync-pack'), findsNothing);
    expect(msTextContaining('Prima configurazione delle mod'), findsOneWidget);
  });

  testWidgets('first time with other changes: the count and the list match', (t) async {
    final s = modState(packIsNew: true);
    await pumpApp(t, s, size: _big);
    final mp = s.modpack('creativo');
    expect(mp.firstSetup, isTrue);
    final lines = changeLines(t.element(find.byType(AppSidebar)), mp.changes!, packIsNew: true);
    expect(lines.first, 'Prima configurazione delle mod');
    expect(lines, hasLength(mp.changeCount));
    expect(_changes(mp.changeCount), findsOneWidget);
    expect(msText(RegExp('^Prima configurazione delle mod')), findsOneWidget);
  });

  testWidgets('search: install, already there, not for this loader', (t) async {
    await pumpApp(t, modState(), size: _big);
    Finder row(String title) =>
        find.byWidgetPredicate((w) => w is MsListRow && w.title == title, description: title);
    Finder inRow(String title, Finder f) => find.descendant(of: row(title), matching: f);
    expect(inRow('Waystones', msButton('Installa')), findsOneWidget);
    expect(inRow('Balm', msButton('Installa')), findsNothing);
    expect(inRow('Mekanism', msButton('Installa')), findsNothing);
  });

  testWidgets('Modrinth unreachable: said once, the installed mods stay', (t) async {
    await pumpApp(t, modState(modrinthDown: true), size: _big);
    expect(
      find.byWidgetPredicate((w) => w is MsAlert && w.title == 'Modrinth non risponde'),
      findsWidgets,
    );
    expect(find.byWidgetPredicate((w) => w is MsListRow && w.title == 'Create'), findsWidgets);
  });

  testWidgets('apply in progress: which mod and how far, no second apply', (t) async {
    await pumpApp(
      t,
      modState(
        search: false,
        apply: const Applying(
          'download',
          done: 3 << 20,
          total: 4 << 20,
          current: 'Farmers Delight',
        ),
      ),
      size: _big,
    );
    expect(msTextContaining('Farmers Delight'), findsWidgets);
    expect(t.widgetList<MsProgress>(find.byType(MsProgress)).map((p) => p.value), contains(.75));
    for (final b in t.widgetList<MsButton>(msButton('Applica e carica…'))) {
      expect(b.onPressed, isNull);
    }
  });

  testWidgets('change version or loader: ready, blocking and by hand; «Cambia…» asks', (t) async {
    final s = modState(dirty: false, search: false);
    RetargetDialog.debugReport = _report(s.modpack('creativo').base!);
    await pumpApp(t, s, size: _big);
    await t.tap(msButton('Cambia versione o loader…'));
    await t.pump(const Duration(milliseconds: 400));
    expect(t.widgetList<MsStat>(find.byType(MsStat)).map((x) => '${x.value} ${x.label}'), [
      '6 pronte per 1.21.1',
      '2 bloccano',
      '1 da controllare',
    ]);
    expect(msButton('Avvisami quando sono pronte'), findsOneWidget);
    await t.tap(msButton('Cambia e rimuovi 2 mod…'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(LoaderChangeDialog), findsOneWidget);
    await t.tap(msButton('Resta su Fabric'));
    await t.pump(const Duration(milliseconds: 400));
    expect(s.modpack('creativo').dirty, isFalse);
  });

  testWidgets('player pack without Prism: download it, look again, or export', (t) async {
    final s = modState(client: true, dirty: false, prism: false);
    await pumpApp(t, s, size: _big);
    expect(msButton('Apri in Prism'), findsNothing);
    expect(msButton('Esporta il file .mrpack…'), findsOneWidget);
    expect(msButton('Cerca di nuovo'), findsOneWidget);
    await t.tap(msButton('Scarica Prism Launcher'));
    await t.pump();
    expect((s.modpackEnv.tools as FakeTools).opened.single, contains('prismlauncher.org'));
  });

  testWidgets('player pack of a vanilla server: only the address to copy', (t) async {
    await pumpApp(
      t,
      modState(
        space: 'survival',
        client: true,
        dirty: false,
        pack: Pack(name: 'Creativo', mcVersion: '1.21.4', loader: Loader.vanilla),
      ),
      size: _big,
    );
    expect(
      find.textContaining('è vanilla: niente da installare', findRichText: true),
      findsOneWidget,
    );
    expect(msButton('Copia indirizzo'), findsOneWidget);
    expect(msButton('Apri in Prism'), findsNothing);
  });

  testWidgets('player pack with no address yet: not the name of the server instead', (t) async {
    final vanilla = Pack(name: 'Creativo', mcVersion: '1.21.4', loader: Loader.vanilla);
    await pumpApp(t, modState(client: true, dirty: false, pack: vanilla), size: _big);
    expect(msButton('Copia indirizzo'), findsNothing);
    expect(msTextContaining('compare qui quando qualcuno gioca'), findsOneWidget);
    expect(msTextContaining('indirizzo Creativo'), findsNothing);

    await pumpApp(
      t,
      modState(client: true, dirty: false, installed: const ClientInstall(target: 'prism', n: 57)),
      size: _big,
    );
    expect(msTextContaining('entra su Creativo'), findsNothing);
    expect(msTextContaining('Multigiocatore: Creativo'), findsNothing);
    // the notice above and the last step of Prism
    expect(msTextContaining('compare qui quando qualcuno gioca'), findsNWidgets(2));
  });

  group('dialogs: what they say and answer', () {
    final b = basePack();
    Future<(T, Set<String>)> ask<T>(
      WidgetTester t,
      Future<T> Function(BuildContext) open,
      String press, {
      Future<void> Function()? before,
    }) async {
      await pumpApp(t, modState(dirty: false, search: false));
      final r = open(t.element(find.byType(AppSidebar)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      final rows = {
        for (final w in t.widgetList<MsListRow>(
          find.descendant(of: find.byType(MsDialog), matching: find.byType(MsListRow)),
        ))
          '${w.title}: ${w.meta.join(', ')}',
      };
      await before?.call();
      await t.tap(msButton(press));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      return (await r, rows);
    }

    testWidgets('dependencies: listed, added together', (t) async {
      final waystones = mod('Waystones', version: '21.1.25', requires: ['BALMBALM']);
      final balm = mod('Balm', project: 'BALMBALM', version: '21.0.46', auto: true);
      Future<bool> open(BuildContext c) => showAddDialog(
        c,
        AddPlan(
          projectId: waystones.projectId!,
          mod: waystones,
          dependencies: [balm],
          satisfied: [fabricApi],
        ),
        name: 'Waystones',
        loader: Loader.fabric,
        mcVersion: '1.21.1',
      );
      final (yes, rows) = await ask(t, open, 'Aggiungi le 2 mod');
      expect(yes, isTrue);
      expect(rows, contains('Balm 21.0.46: obbligatoria per Waystones'));
      expect(rows, contains('Fabric API: obbligatoria, già presente: la 0.116.6 è compatibile'));
      expect((await ask(t, open, 'Annulla')).$1, isFalse);
    });

    testWidgets('update that cannot be installed: stay or hide it', (t) async {
      Future<BlockedUpdateChoice> open(BuildContext c) =>
          showBlockedUpdateDialog(c, sampleUpdates(b)[2], name: (_) => 'Sodium');
      expect((await ask(t, open, 'Resta su 1.8.8')).$1, BlockedUpdateChoice.stay);
      expect((await ask(t, open, 'Nascondi l\'aggiornamento')).$1, BlockedUpdateChoice.hide);
    });

    testWidgets('someone plays: queued unless the switch is turned off', (t) async {
      Future<bool> open(BuildContext c) => showLockedApplyDialog(
        c,
        holder: 'bob',
        server: 'Survival',
        changes: 3,
        next: 129,
        since: '48 min',
        online: 2,
      );
      expect((await ask(t, open, 'Attendi')).$1, isTrue);
      final (queued, _) = await ask(
        t,
        open,
        'Attendi',
        before: () async {
          await t.tap(
            find.descendant(of: find.byType(MsDialog), matching: find.byType(MsCheckbox)),
          );
          await t.pump();
        },
      );
      expect(queued, isFalse);
    });

    testWidgets('CurseForge: opens the page; a wrong file is refused', (t) async {
      final dir = Directory.systemTemp.createTempSync('ms_cf');
      addTearDown(() => dir.deleteSync(recursive: true));
      final wrong = File('${dir.path}/other.jar')..writeAsStringSync('not that one');
      final cf = tweaks.copyWith(
        name: 'Torri Antiche',
        source: PackSource.curseforge,
        curseforge: const CurseForgeRef(pageUrl: 'https://www.curseforge.com/x'),
      );
      final s = modState(dirty: false, search: false);
      await pumpApp(t, s);
      unawaited(
        showCurseForgeDialog(
          t.element(find.byType(AppSidebar)),
          cf,
          root: dir.path,
          loader: Loader.fabric,
          mcVersion: '1.21.1',
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(msButton('Apri la pagina su CurseForge'));
      expect((s.modpackEnv.tools as FakeTools).opened.single, 'https://www.curseforge.com/x');
      await t.enterText(
        find.descendant(of: find.byType(MsDialog), matching: find.byType(EditableText)),
        wrong.path,
      );
      await t.runAsync(() async {
        await t.tap(msButton('Usa il file'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pump();
      expect(
        find.textContaining('l\'impronta non corrisponde', findRichText: true),
        findsOneWidget,
      );
      expect(find.byType(CurseForgeDialog), findsOneWidget);
      expect(dir.listSync(), hasLength(1), reason: 'nothing copied');
    });
  });

  group('golden', () {
    testWidgets('Mods tab with changes and search', (t) async {
      await expectAppGolden(t, 'modpack_mods', modState(), size: _big);
    });

    testWidgets('detail of a mod beside the list', (t) async {
      await expectAppGolden(
        t,
        'modpack_detail',
        modState(dirty: false, search: false),
        size: _big,
        prepare: (t) => _open(t, 'Sodium'),
      );
    });

    testWidgets('Mods tab in game with Modrinth unreachable', (t) async {
      await expectAppGolden(
        t,
        'modpack_locked',
        modState(space: 'survival', modrinthDown: true),
        size: _big,
      );
    });

    testWidgets('apply in progress', (t) async {
      await expectAppGolden(
        t,
        'modpack_applying',
        modState(
          search: false,
          apply: const Applying(
            'download',
            done: 3 << 20,
            total: 4 << 20,
            current: 'Farmers Delight',
          ),
        ),
      );
    });

    testWidgets('change version or loader: mod check', (t) async {
      final s = modState(dirty: false, search: false);
      RetargetDialog.debugReport = _report(s.modpack('creativo').base!);
      await expectAppGolden(
        t,
        'modpack_retarget',
        s,
        size: _big,
        prepare: (t) async {
          await t.tap(msButton('Cambia versione o loader…'));
          await t.pump(const Duration(milliseconds: 400));
        },
      );
    });

    testWidgets('player pack, old', (t) async {
      await expectAppGolden(
        t,
        'modpack_client',
        modState(
          client: true,
          dirty: false,
          installed: const ClientInstall(target: 'prism', n: 54),
        ),
        size: _big,
      );
    });

    testWidgets('player pack, Prism not found', (t) async {
      await expectAppGolden(
        t,
        'modpack_client_noprism',
        modState(client: true, dirty: false, prism: false),
      );
    });

    testWidgets('player pack, vanilla server', (t) async {
      await expectAppGolden(
        t,
        'modpack_client_vanilla',
        modState(
          client: true,
          dirty: false,
          pack: Pack(name: 'Creativo', mcVersion: '1.21.4', loader: Loader.vanilla),
        ),
      );
    });
  });

  group('dialogs: golden', () {
    Future<void> dialog(
      WidgetTester t,
      String name,
      Future<Object?> Function(BuildContext) open,
    ) async {
      await expectAppGolden(
        t,
        'modpack_dialog_$name',
        modState(dirty: false, search: false),
        prepare: (t) async {
          unawaited(open(t.element(find.byType(AppSidebar))));
          await t.pump();
          await t.pump(const Duration(milliseconds: 400));
        },
      );
    }

    final b = basePack();
    final waystones = mod('Waystones', version: '21.1.25', requires: ['BALMBALM']);
    final balm = mod('Balm', project: 'BALMBALM', version: '21.0.46', auto: true);

    testWidgets('dependencies', (t) async {
      await dialog(
        t,
        'add',
        (c) => showAddDialog(
          c,
          AddPlan(
            projectId: waystones.projectId!,
            mod: waystones,
            dependencies: [balm],
            satisfied: [fabricApi],
          ),
          name: 'Waystones',
          loader: Loader.fabric,
          mcVersion: '1.21.1',
        ),
      );
    });

    testWidgets('incompatible update', (t) async {
      await dialog(
        t,
        'blocked',
        (c) => showBlockedUpdateDialog(c, sampleUpdates(b)[2], name: (_) => 'Sodium'),
      );
    });

    testWidgets('loader change', (t) async {
      await dialog(
        t,
        'loader',
        (c) => showLoaderChangeDialog(c, _report(b), server: 'Creativo', head: 57),
      );
    });

    testWidgets('CurseForge', (t) async {
      final cf = mod('Torri Antiche', manual: true, file: 'torri-antiche.jar').copyWith(
        name: 'Torri Antiche',
        source: PackSource.curseforge,
        curseforge: const CurseForgeRef(
          pageUrl: 'https://www.curseforge.com/minecraft/mc-mods/torri',
        ),
      );
      await dialog(
        t,
        'curseforge',
        (c) => showCurseForgeDialog(
          c,
          cf,
          root: '/tmp/mondi/creativo',
          loader: Loader.fabric,
          mcVersion: '1.21.1',
        ),
      );
    });

    testWidgets('apply while someone plays', (t) async {
      await dialog(
        t,
        'locked',
        (c) => showLockedApplyDialog(
          c,
          holder: 'bob',
          server: 'Survival',
          changes: 3,
          next: 129,
          since: '48 min',
          online: 2,
        ),
      );
    });

    testWidgets('apply and upload', (t) async {
      await dialog(
        t,
        'confirm',
        (c) => showApplyConfirmDialog(
          c,
          diff: PackDiff(b, draftPack(b)),
          server: 'Creativo',
          next: 58,
          head: 57,
        ),
      );
    });

    testWidgets('removal with the dependents', (t) async {
      await dialog(t, 'remove', (c) => showRemoveDialog(c, planRemove(b, fabricApi.key)));
    });

    testWidgets('detail of a mod', (t) async {
      await dialog(
        t,
        'detail',
        (c) => showModDetailDialog(c, AppStateScope.read(c).modpack('creativo'), sodium.key),
      );
    });

    testWidgets('detail of a manually added mod', (t) async {
      await dialog(
        t,
        'detail_manual',
        (c) => showModDetailDialog(c, AppStateScope.read(c).modpack('creativo'), tweaks.key),
      );
    });
  });

  testWidgets('mods: read-only because someone is uploading', (t) async {
    final s = modState(space: 'survival')..debugSet(spaces: savingSpaces());
    await pumpApp(t, s, size: const Size(1280, 2400));
    expect(find.textContaining('sta giocando', findRichText: true), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) => w is MsAlert && w.title.startsWith('${homeSpaces().first.lock!.name} sta caricando'),
      ),
      findsOneWidget,
    );
    expect(
      msTextContaining('${homeSpaces().first.lock!.name} sta caricando: le modifiche aspettano'),
      findsOneWidget,
    );
  });

  testWidgets('400 installed mods', (t) async {
    final b = basePack();
    final m = b.mods.first;
    final many = b.copyWith(
      mods: [
        for (var i = 0; i < 400; i++)
          m.copyWith(name: 'Mod ${1000 + i}', path: 'mods/m$i.jar', projectId: 'P$i'),
      ],
    );
    await pumpApp(t, modState(pack: many, dirty: false, search: false));
    await t.pump();
    final rows = find.byType(ModRow, skipOffstage: false);
    expect(rows, findsNWidgets(LazyRows.step));
    // search and filters still look at all of them
    await t.enterText(find.byType(EditableText).first, 'mod 1399');
    await t.pump();
    expect(rows, findsOneWidget);
    await t.enterText(find.byType(EditableText).first, '');
    await t.pump();
    await scrollToEnd(t, rows);
    expect(rows, findsNWidgets(400));
  });

  testWidgets('mods: own upload, said to oneself, with no notice to ask for', (t) async {
    final s = modState(space: 'survival')..debugSet(spaces: savingSpaces(who: sampleMe));
    await pumpApp(t, s, size: const Size(1280, 2400));
    expect(msText('Stai caricando: le mod sono in sola lettura'), findsOneWidget);
    expect(msTextContaining('Stai caricando: le modifiche aspettano'), findsOneWidget);
    expect(msTextContaining('${sampleMe.name} sta caricando'), findsNothing);
    expect(msButton('Avvisa quando è libero'), findsNothing);
  });

  testWidgets('change of version only: the dialog speaks of versions', (t) async {
    final b = basePack();
    await pumpApp(t, modState(dirty: false, search: false));
    unawaited(
      showLoaderChangeDialog(
        t.element(find.byType(AppSidebar)),
        CompatReport(
          from: b,
          target: const PackTarget('26.1', Loader.fabric),
          loaderVersion: '0.17.0',
          entries: [
            for (final m in b.mods)
              m.key == sodium.key
                  ? ModCompat(
                      mod: m,
                      status: CompatStatus.blocked,
                      blockers: [Blocker(BlockReason.noCompatibleVersion, projectId: m.projectId!)],
                    )
                  : ModCompat(mod: m, status: CompatStatus.ready, next: m),
          ],
        ),
        server: 'Creativo',
        head: 57,
      ),
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(msText('Passare Creativo a Minecraft 26.1?'), findsOneWidget);
    expect(msButton('Resta su Minecraft 1.21.1'), findsOneWidget);
    expect(msButton('Passa a Minecraft 26.1'), findsOneWidget);
    expect(msTextContaining('non disponibili per Fabric 26.1'), findsOneWidget);
    expect(msTextContaining('Cambio di loader'), findsNothing);
    expect(msTextContaining('Passare Creativo a Fabric'), findsNothing);
  });

  group('player pack that cannot be shown', () {
    for (final (phase, title) in [
      (PackPhase.noVersion, ModpackStrings.of(Lang.it).noVersion),
      (PackPhase.error, ModpackStrings.of(Lang.it).loadError),
      (PackPhase.recognizing, ModpackStrings.of(Lang.it).recognizing),
    ]) {
      testWidgets('$phase: it says why, not «loading»', (t) async {
        final s = modState(client: true, search: false, dirty: false);
        s.modpack('creativo').debugSet(phase: phase);
        await pumpApp(t, s);
        expect(msText(title), findsOneWidget);
        expect(msText(ModpackStrings.of(Lang.it).loading), findsNothing);
        expect(msButton('Riprova'), phase == PackPhase.error ? findsOneWidget : findsNothing);
      });
    }
  });

  group('file added by hand', () {
    for (final (lang, open, title, text) in [
      (Lang.it, 'Da file…', 'Aggiungi la mod', 'File non trovato.'),
      (Lang.en, 'From file…', 'Add the mod', 'File not found.'),
    ]) {
      testWidgets('a path that is not there: said in ${lang.name}', (t) async {
        final s = modState(search: false, dirty: false);
        s.config.lang = lang.name;
        await pumpApp(t, s, size: const Size(1280, 2400));
        await t.tap(msButton(open));
        await t.pump(const Duration(milliseconds: 400));
        final dialog = find.byType(MsDialog);
        await t.enterText(
          find.descendant(of: dialog, matching: find.byType(EditableText)),
          '/nowhere/none.jar',
        );
        await t.tap(find.descendant(of: dialog, matching: msButton(title)));
        await t.pump();
        await t.pump();
        expect(msText(text), findsOneWidget);
        expect(msTextContaining('FileSystemException'), findsNothing);
      });
    }

    testWidgets('closed before the answer: nothing breaks', (t) async {
      final s = modState(search: false, dirty: false);
      await pumpApp(t, s, size: const Size(1280, 2400));
      await t.tap(msButton('Da file…'));
      await t.pump(const Duration(milliseconds: 400));
      // it is there and cannot be read: the answer comes from the disk
      final dir = Directory.systemTemp.createTempSync('ms_jar');
      addTearDown(() => dir.deleteSync(recursive: true));
      final jar = File('${dir.path}/none.jar')..writeAsStringSync('x');
      Process.runSync('chmod', ['000', jar.path]);
      final dialog = find.byType(MsDialog);
      await t.enterText(find.descendant(of: dialog, matching: find.byType(EditableText)), jar.path);
      await t.tap(find.descendant(of: dialog, matching: msButton('Aggiungi la mod')));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      expect(find.byType(MsDialog), findsNothing);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump();
      expect(t.takeException(), isNull);
    }, skip: !Platform.isLinux);
  });

  test('one of something is not «1 mods»', () {
    final it = AppStrings(Lang.it), en = AppStrings(Lang.en);
    expect(en.modpack.removeButton('X', 1), 'Remove X and 1 mod');
    expect(en.modpack.removeButton('X', 2), 'Remove X and 2 mods');
    expect(en.modpack.readyFoot(1, '26.1', 5), startsWith('The ready mod moves to its 26.1'));
    expect(it.modpack.readyFoot(1, '26.1', 5), startsWith('La mod pronta passa'));
    expect(it.modpack.readyFoot(2, '26.1', 5), startsWith('Le 2 pronte passano'));
    expect(en.newServer.nextMods(1), 'Next (1 mod)');
    expect(it.server.pulledText(1, 1), '1 file scritto, 1 rimosso.');
    expect(it.server.pulledText(2, 0), '2 file scritti, 0 rimossi.');
    expect(en.server.pulledText(1, 0), '1 file written, 0 removed.');
    expect(
      it.session.noticeText('unreadableKept', ['a'], Strings.of(Lang.it)),
      startsWith('1 file in uso non letto:'),
    );
    expect(
      en.session.noticeText('unreadableKept', ['a'], Strings.of(Lang.en)),
      startsWith('1 file in use'),
    );
  });
}

/// Check for NeoForge: all ready except Sodium and Iris; the manual mod
/// to be checked.
CompatReport _report(Pack b) => CompatReport(
  from: b,
  target: const PackTarget('1.21.1', Loader.neoforge),
  loaderVersion: '21.1.172',
  entries: [
    for (final m in b.mods)
      if (m.source == PackSource.manual)
        ModCompat(mod: m, status: CompatStatus.manual)
      else if (m.key == sodium.key || m.key == iris.key)
        ModCompat(
          mod: m,
          status: CompatStatus.blocked,
          blockers: [Blocker(BlockReason.noCompatibleVersion, projectId: m.projectId!)],
        )
      else
        ModCompat(mod: m, status: CompatStatus.ready, next: m),
  ],
);
