// Support for the screen tests: the app with preloaded data (no network),
// design system fonts and goldens.
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/app.dart';
import 'package:minesync_desktop/src/platform/platform.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'modpack_fakes.dart';
import 'space_fakes.dart';

/// Loads the ms_ui fonts into the test engine.
Future<void> loadFonts() async {
  Future<void> fam(String name, List<String> files) async {
    final l = FontLoader('packages/ms_ui/$name');
    for (final f in files) {
      l.addFont(rootBundle.load('packages/ms_ui/assets/fonts/$f'));
    }
    await l.load();
  }

  await fam('AtkinsonHyperlegible', [
    'AtkinsonHyperlegible-Regular.ttf',
    'AtkinsonHyperlegible-Bold.ttf',
  ]);
  await fam('JetBrainsMono', ['JetBrainsMono-wght.ttf']);
}

/// Sample data: hub, players and servers with generic names.
const sampleMe = Me(id: 'a1a1a1a1a1', name: 'alice', admin: true);

HubInfo sampleHub({bool admin = true}) => HubInfo(
  name: 'Homelab',
  version: '0.1.0',
  api: 1,
  time: DateTime.utc(2026, 11, 22, 18).millisecondsSinceEpoch,
  disk: const DiskInfo(free: 18 << 30, total: 2000 << 30, minFree: 1 << 30),
  me: Me(id: sampleMe.id, name: sampleMe.name, admin: admin),
);

GenerationSummary sampleGen(
  int n, {
  String author = 'bob',
  GenerationKind kind = GenerationKind.autosave,
}) => GenerationSummary(
  n: n,
  parent: n - 1,
  digest: n.toRadixString(16).padLeft(64, '0'),
  authorId: author,
  author: author,
  message: '',
  ts: DateTime.utc(2026, 11, 22, 17, 30).millisecondsSinceEpoch,
  kind: kind,
  stats: const GenerationStats(files: 1200, size: 900 << 20, added: 3, changed: 40),
);

/// The README screenshots are in English and show the current version: their
/// tests turn this on. Each test file runs on its own, so the others keep the
/// Italian names.
bool readmeNames = false;

List<SpaceSummary> sampleSpaces() => [
  SpaceSummary(
    id: 'survival',
    name: 'Survival',
    profile: Profile.minecraft,
    createdAt: 0,
    head: sampleGen(128),
    lock: LockHolder(
      memberId: 'b2',
      name: 'bob',
      since: DateTime.utc(2026, 11, 22, 17, 30).millisecondsSinceEpoch,
      lastBeat: DateTime.utc(2026, 11, 22, 18).millisecondsSinceEpoch,
      stale: false,
      info: const LockInfo(action: 'play', players: ['bob', 'carol'], port: 25565),
    ),
  ),
  SpaceSummary(
    id: 'creativo',
    name: readmeNames ? 'Creative' : 'Creativo',
    profile: Profile.minecraft,
    createdAt: 0,
    head: sampleGen(57, author: 'carol'),
    lock: null,
  ),
  SpaceSummary(
    id: 'avventura',
    name: readmeNames ? 'Adventure' : 'Avventura',
    profile: Profile.minecraft,
    createdAt: 0,
    head: sampleGen(212),
    lock: const LockHolder(
      memberId: 'c3',
      name: 'carol',
      since: 0,
      lastBeat: 0,
      stale: true,
      info: LockInfo(action: 'play'),
    ),
  ),
];

/// Creates the app state without network, in a temporary configuration
/// folder, and populates it with [setup].
AppState testState({
  void Function(AppState)? setup,
  Map<String, Object?> prefs = const {},
  ModpackEnv? modpack,
  PlatformServices? platform,
}) {
  final dir = Directory.systemTemp.createTempSync('ms_app_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  final s = AppState(
    AppDeps(
      configDir: dir.path,
      platform: platform ?? PlatformServices.inert(),
      modpack: modpack ?? fakeModpackEnv(),
    ),
  );
  s.config.prefs.addAll(prefs);
  useFakes(s);
  s.debugSet(
    connection: Connection.online,
    hub: sampleHub(),
    latencyMs: 42,
    spaces: sampleSpaces(),
  );
  setup?.call(s);
  addTearDown(s.dispose);
  return s;
}

/// Mounts the app at [dpr] on a logical window of [size].
Future<void> pumpApp(
  WidgetTester t,
  AppState state, {
  PlatformServices? platform,
  double dpr = 1.0,
  Size size = const Size(1280, 860),
}) async {
  t.view
    ..devicePixelRatio = dpr
    ..physicalSize = size * dpr;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    RepaintBoundary(
      key: const Key('app'),
      child: MinesyncApp(
        state: state,
        platform: platform ?? PlatformServices.inert(),
        os: MsTitlebarOs.linux,
      ),
    ),
  );
  await t.pump();
}

/// Golden of the whole window, at physical resolution. The library has its own
/// goldens at the other scales.
Future<void> expectAppGolden(
  WidgetTester t,
  String name,
  AppState state, {
  Size size = const Size(1280, 860),
  Future<void> Function(WidgetTester t)? prepare,
}) async {
  await pumpApp(t, state, size: size);
  // e.g. open a dialog
  await prepare?.call(t);
  // springs at rest
  await t.pump(const Duration(seconds: 1));
  final ro = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('app')));
  final img = (await t.runAsync(ro.toImage))!;
  await expectLater(img, matchesGoldenFile('goldens/$name/dpr_1.00.png'));
  img.dispose();
}
