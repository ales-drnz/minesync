// Support for the tests of ms_views: a server in every state, the scope and a
// window.
//
//   TZ=UTC flutter test --update-goldens   makes the goldens again
//   TZ=UTC flutter test                    compares them, with no tolerance
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_l10n/ui.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

const desktop = Size(1440, 900);
const phone = Size(390, 844);

/// 22 November 2026, 18:02.
final now = DateTime.utc(2026, 11, 22, 18, 2);
int ago({int days = 0, int hours = 0, int minutes = 0}) =>
    now.subtract(Duration(days: days, hours: hours, minutes: minutes)).millisecondsSinceEpoch;

const alice = Me(id: 'a', name: 'alice', admin: true);
const bob = Me(id: 'b', name: 'bob', admin: false);

GenerationSummary version({
  int n = 128,
  GenerationKind kind = GenerationKind.autosave,
  String author = 'bob',
  String message = '',
  int? ts,
  int changed = 40,
  int? from,
  String? path,
  List<DamagedFile> damaged = const [],
}) => GenerationSummary(
  n: n,
  parent: n - 1,
  digest: 'd$n',
  authorId: author,
  author: author,
  message: message,
  ts: ts ?? ago(minutes: 4),
  kind: kind,
  stats: GenerationStats(files: 1200, size: 900 << 20, added: 2, changed: changed, removed: 1),
  restoredFrom: from,
  restoredPath: path,
  damaged: damaged,
);

LockHolder lock({
  Me who = bob,
  bool stale = false,
  bool upload = false,
  List<String> players = const ['bob', 'carol'],
  String? ip = '192.0.2.10',
  int? lastBeat,
}) => LockHolder(
  memberId: who.id,
  name: who.name,
  since: ago(minutes: 34),
  lastBeat: lastBeat ?? ago(minutes: stale ? 6 : 0),
  stale: stale,
  info: LockInfo(action: upload ? 'push' : 'play', players: upload ? const [] : players),
  ip: ip,
);

SpaceSummary server({
  String id = 'survival',
  String name = 'Survival',
  LockHolder? held,
  bool empty = false,
  String? dns = 'zerotier.survival.internal',
  SessionRecord? last,
  Profile profile = Profile.minecraft,
}) => SpaceSummary(
  id: id,
  name: name,
  profile: profile,
  createdAt: 0,
  head: empty ? null : version(),
  lock: held,
  dnsName: dns,
  world: const WorldChip(
    mcVersion: '1.21.1',
    loader: Loader.fabric,
    loaderVersion: '0.16.9',
    mods: 42,
  ),
  lastSession: last,
);

HubEvent event(
  String type, {
  int seq = 1,
  Map<String, Object?> data = const {},
  String? space = 'survival',
  String? actor = 'bob',
  int minutes = 0,
}) => HubEvent(
  seq: seq,
  ts: ago(minutes: minutes),
  type: type,
  space: space,
  actor: actor,
  data: data,
);

final en = UiStrings(Lang.en);
final it = UiStrings(Lang.it);

/// Shows [child] in an app: a scope, a navigator and a page that scrolls.
Future<void> show(
  WidgetTester t,
  Widget child, {
  Size size = desktop,
  UiStrings? strings,
  double textScale = 1,
  MsThemeData theme = const MsThemeData(),
  double? width,
}) async {
  t.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  await t.pumpWidget(
    MsTheme(
      data: theme,
      child: WidgetsApp(
        // a new app each time: a dialog left open does not stay
        key: UniqueKey(),
        color: theme.colors.surface,
        debugShowCheckedModeBanner: false,
        pageRouteBuilder: <T>(settings, builder) =>
            PageRouteBuilder<T>(settings: settings, pageBuilder: (c, _, _) => builder(c)),
        builder: (context, page) => ViewsScope(
          strings: strings ?? en,
          now: () => now,
          localTime: (ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
          child: page!,
        ),
        home: ColoredBox(
          color: theme.colors.surface,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width ?? size.width - 32, child: child),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pump();
}

/// Shows a button and opens with it what [open] opens.
Future<List<T>> showAsk<T>(
  WidgetTester t,
  Future<T> Function(BuildContext context) open, {
  Size size = desktop,
  UiStrings? strings,
  double textScale = 1,
  MsThemeData theme = const MsThemeData(),
}) async {
  final answers = <T>[];
  await show(
    t,
    Builder(
      builder: (context) =>
          MsButton(label: 'open', onPressed: () async => answers.add(await open(context))),
    ),
    size: size,
    strings: strings,
    textScale: textScale,
    theme: theme,
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  return answers;
}

/// Loads the fonts of ms_ui into the test engine.
Future<void> loadMsFonts() async {
  Future<void> family(String name, List<String> files) async {
    final l = FontLoader('packages/ms_ui/$name');
    for (final f in files) {
      l.addFont(rootBundle.load('packages/ms_ui/assets/fonts/$f'));
    }
    await l.load();
  }

  await family('AtkinsonHyperlegible', [
    'AtkinsonHyperlegible-Regular.ttf',
    'AtkinsonHyperlegible-Bold.ttf',
  ]);
  await family('JetBrainsMono', ['JetBrainsMono-wght.ttf']);
}
