// Web UI test support: state with sample data (no network), app mounted on a
// path, design system fonts and goldens at dpr 1.0. Goldens generated on Linux with TZ=UTC.
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_hub_web/src/app.dart';
import 'package:minesync_hub_web/src/router.dart';
import 'package:minesync_hub_web/src/state/hub_state.dart';
import 'package:ms_protocol/ms_protocol.dart';

import 'fake_hub_api.dart';
import 'fake_platform.dart';
import 'fixtures.dart';

export 'fake_hub_api.dart';
export 'fake_platform.dart';
export 'finders.dart';
export 'fixtures.dart';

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

/// State with sample hub, servers and activity, already "online", without
/// timers. [me] chooses who is looking (alice admin, bob member); [setup]
/// modifies it.
HubState testState({
  Me me = alice,
  FakeHubApi? api,
  FakePlatform? platform,
  void Function(HubState s)? setup,
}) {
  final a = api ?? FakeHubApi(hub: sampleHub(me: me));
  final s = HubState(HubDeps(api: a, platform: platform ?? FakePlatform(), clock: () => testNow));
  s.debugSet(
    connection: HubConnection.online,
    hub: a.hubInfo,
    latencyMs: 18,
    spaces: a.spaceList,
    events: a.eventLog,
  );
  setup?.call(s);
  addTearDown(s.dispose);
  return s;
}

/// The fake API behind [s].
FakeHubApi fakeApi(HubState s) => s.api as FakeHubApi;

/// The fake platform behind [s].
FakePlatform fakePlatform(HubState s) => s.platform as FakePlatform;

/// The history of a browser tab: the steps the app adds or replaces, and Back.
class FakeHistory {
  FakeHistory(WidgetTester t, String first) : steps = [first] {
    _binding = t.binding;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, (c) async {
      if (c.method != 'routeInformationUpdated') return null;
      final m = c.arguments as Map<Object?, Object?>;
      steps.removeRange(_at + 1, steps.length);
      if (m['replace'] == true) {
        steps[_at] = '${m['uri']}';
      } else {
        steps.add('${m['uri']}');
        _at++;
      }
      return null;
    });
  }

  late final TestWidgetsFlutterBinding _binding;

  /// Addresses, from the oldest.
  final List<String> steps;
  int _at = 0;

  String get address => steps[_at];

  Future<void> back() async {
    if (_at == 0) return;
    await _binding.handlePushRoute(steps[--_at]);
  }
}

/// Mounts the app on [location] at [dpr] in a logical window of [size].
Future<FakeHistory> pumpHub(
  WidgetTester t,
  HubState state, {
  String location = '/',
  double dpr = 1.0,
  Size size = const Size(1280, 900),
}) async {
  t.view
    ..devicePixelRatio = dpr
    ..physicalSize = size * dpr;
  addTearDown(t.view.reset);
  final history = FakeHistory(t, location);
  if (state.platform case final FakePlatform p) p.onBack = history.back;
  final router = buildRouter(initialLocation: location);
  addTearDown(router.dispose);
  await t.pumpWidget(
    RepaintBoundary(
      key: const Key('app'),
      child: HubWebApp(state: state, router: router),
    ),
  );
  await t.pump();
  await t.pump();
  return history;
}

/// Golden of the whole window at dpr 1.0.
Future<void> expectHubGolden(
  WidgetTester t,
  String name,
  HubState state, {
  String location = '/',
  Size size = const Size(1280, 900),
  Future<void> Function(WidgetTester t)? prepare,
}) async {
  await pumpHub(t, state, location: location, size: size);
  await prepare?.call(t);
  final ro = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('app')));
  final img = (await t.runAsync(ro.toImage))!;
  await expectLater(img, matchesGoldenFile('goldens/$name/dpr_1.00.png'));
  img.dispose();
}

/// Browser tab title of the page shown.
String documentTitle(WidgetTester t) => t.widgetList<Title>(find.byType(Title)).last.title;

/// Lets short animations (dialogs, notifications) finish. pumpAndSettle is not
/// used: the mark of the live connection always pulses.
Future<void> settle(WidgetTester t) async {
  await t.pump();
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
