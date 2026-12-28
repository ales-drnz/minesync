// Home: servers by lock state, warnings, activity, empty state,
// «New server» dialog.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/dialogs/gc_dialog.dart';
import 'package:minesync_desktop/src/screens/new_server/new_server_screen.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:minesync_desktop/src/state/space_types.dart';
import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show ActivityRow;

import 'support/app_harness.dart';
import 'support/finders.dart';

/// Sample activity (the oldest first).
List<HubEvent> sampleEvents() {
  int at(int h, int m) => DateTime.utc(2026, 11, 22, h, m).millisecondsSinceEpoch;
  return [
    HubEvent(
      seq: 1,
      ts: DateTime.utc(2026, 11, 21, 21).millisecondsSinceEpoch,
      type: 'gc',
      data: const {'generations': 12, 'blobs': 40, 'bytes': 3 << 30},
    ),
    HubEvent(
      seq: 2,
      ts: at(15, 20),
      type: 'restore',
      space: 'creativo',
      actor: 'bob',
      data: const {'n': 56, 'restoredFrom': 54},
    ),
    HubEvent(seq: 3, ts: at(16, 55), type: 'unlock', space: 'creativo', actor: 'alice'),
    HubEvent(seq: 4, ts: at(17, 30), type: 'lock', space: 'survival', actor: 'bob'),
    HubEvent(
      seq: 5,
      ts: at(18, 2),
      type: 'force',
      space: 'avventura',
      actor: 'alice',
      data: const {'from': 'carol'},
    ),
    HubEvent(
      seq: 6,
      ts: at(18, 3),
      type: 'push',
      space: 'survival',
      actor: 'bob',
      data: const {
        'n': 128,
        'kind': 'autosave',
        'stats': {'files': 1200, 'size': 38 << 20, 'added': 0, 'changed': 4, 'removed': 0},
      },
    ),
  ];
}

/// Home state as in the canvas: a linked server with the prefetch in
/// progress and the Minecraft layout recognized.
/// Sample servers with the host's address and a recent stale lock.
List<SpaceSummary> homeSpaces() {
  final base = sampleSpaces();
  final ms = DateTime.utc(2026, 11, 22, 17, 58).millisecondsSinceEpoch;
  SpaceSummary withLock(
    SpaceSummary sp,
    LockHolder? l, {
    String? dnsName,
    WorldChip? world,
    SessionRecord? lastSession,
  }) => SpaceSummary(
    id: sp.id,
    name: sp.name,
    profile: sp.profile,
    createdAt: sp.createdAt,
    head: sp.head,
    lock: l,
    dnsName: dnsName,
    world: world,
    lastSession: lastSession,
  );
  final play = base[0].lock!;
  return [
    withLock(
      base[0],
      LockHolder(
        memberId: play.memberId,
        name: play.name,
        since: play.since,
        lastBeat: play.lastBeat,
        stale: false,
        ip: '192.0.2.31',
        info: const LockInfo(action: 'play', players: ['bob', 'carol'], port: 25565),
      ),
      dnsName: 'zerotier.survival.internal',
      world: const WorldChip(
        mcVersion: '1.21.1',
        loader: Loader.fabric,
        loaderVersion: '0.16.9',
        mods: 42,
      ),
    ),
    withLock(
      base[1],
      null,
      world: const WorldChip(mcVersion: '1.21.4', loader: Loader.vanilla),
      lastSession: SessionRecord(
        memberId: 'c3',
        name: 'carol',
        start: DateTime.utc(2026, 11, 21, 20).millisecondsSinceEpoch,
        end: DateTime.utc(2026, 11, 21, 22, 10).millisecondsSinceEpoch,
        ended: SessionEnd.released,
      ),
    ),
    withLock(
      base[2],
      LockHolder(
        memberId: 'c3',
        name: 'carol',
        since: ms - 3600000,
        lastBeat: ms,
        stale: true,
        info: const LockInfo(action: 'play'),
      ),
      world: const WorldChip(mcVersion: '1.21.1', loader: Loader.neoforge, mods: 212),
    ),
  ];
}

/// Survival held by [who] (alice unless said) only to upload.
List<SpaceSummary> savingSpaces({Me? who}) => [
  for (final sp in homeSpaces())
    sp.id == 'survival'
        ? SpaceSummary.fromJson({
            ...sp.toJson(),
            'lock': {
              ...sp.lock!.toJson(),
              if (who != null) ...{'memberId': who.id, 'name': who.name},
              'info': const LockInfo(action: 'push').toJson(),
            },
          })
        : sp,
];

AppState homeState({bool admin = true, bool fullDisk = true}) => testState(
  setup: (s) {
    s.debugSet(
      spaces: homeSpaces(),
      events: sampleEvents(),
      hub: fullDisk ? sampleHub(admin: admin) : roomyHub(admin: admin),
    );
    s.config.links['creativo'] = '/tmp/mondi/creativo';
    s
        .spaceState('creativo')
        .debugSet(
          baseN: 55,
          scan: const LocalScan(
            exists: true,
            layout: ServerLayout(
              workDir: '/tmp/mondi/creativo',
              label: 'run.sh',
              loader: 'vanilla',
              mcVersion: '1.21.4',
            ),
          ),
          transfer: const Transfer(
            op: SpaceOp.pull,
            phase: 'download',
            done: 63,
            total: 100,
            background: true,
            target: 57,
          ),
        );
  },
);

HubInfo roomyHub({bool admin = true}) {
  final h = sampleHub(admin: admin);
  return HubInfo(
    name: h.name,
    version: h.version,
    api: h.api,
    time: h.time,
    disk: const DiskInfo(free: 900 << 30, total: 2000 << 30, minFree: 1 << 30),
    me: h.me,
  );
}

void main() {
  setUpAll(loadFonts);

  testWidgets('prefetch in the sidebar: only while downloading, gone at 100%', (t) async {
    final s = homeState();
    await pumpApp(t, s);
    await t.pump();
    final box = msTextContaining('Scarico in anticipo Creativo');
    expect(box, findsOneWidget, reason: 'visible at 63%');
    for (final (phase, done, total) in [('scan', 0, 0), ('download', 100, 100), ('start', 0, 0)]) {
      s
          .spaceState('creativo')
          .debugSet(
            transfer: Transfer(
              op: SpaceOp.pull,
              phase: phase,
              done: done,
              total: total,
              background: true,
            ),
          );
      await t.pump();
      expect(box, findsNothing, reason: '$phase $done/$total: no 0% nor stuck 100%');
    }
  });

  testWidgets('cards by lock state and actions', (t) async {
    final s = homeState();
    await pumpApp(t, s);
    await t.pump();
    // free: «Play» leads to the session
    expect(msText('Gioca'), findsOneWidget);
    // in game: who is playing and how many are online
    expect(msText('bob da 34 min, 2 online'), findsOneWidget);
    // stale: the state is enough, the card offers «What to do» (no repeated
    // sentence)
    expect(msTextContaining('L\'app di carol non risponde'), findsNothing);
    expect(msButton('Cosa fare'), findsOneWidget);
    // prefetch in progress on the linked server
    expect(msText('Download degli aggiornamenti'), findsOneWidget);
    expect(msMeta(['Minecraft 1.21.4', 'Vanilla']), findsOneWidget);
    await t.tap(msText('Gioca'));
    await t.pump();
    expect(s.route, const ServerRoute('creativo'));
  });

  testWidgets('one\'s own hung session: «Riprendi» in the card too', (t) async {
    final s = homeState();
    s.debugSet(
      spaces: [
        for (final sp in homeSpaces())
          sp.id == 'avventura'
              ? SpaceSummary(
                  id: sp.id,
                  name: sp.name,
                  profile: sp.profile,
                  createdAt: sp.createdAt,
                  head: sp.head,
                  lock: LockHolder.fromJson({
                    ...sp.lock!.toJson(),
                    'memberId': sampleMe.id,
                    'name': sampleMe.name,
                  }),
                )
              : sp,
      ],
    );
    await pumpApp(t, s);
    await t.pump();
    expect(msButton('Riprendi'), findsOneWidget);
    expect(msButton('Cosa fare'), findsNothing);
    expect(msText(RegExp('^Tu, nessun segnale')), findsOneWidget);
  });

  testWidgets('warnings: hub disk almost full, offline with retry', (t) async {
    final s = homeState();
    await pumpApp(t, s);
    expect(msTextContaining('Disco dell\'hub quasi pieno'), findsOneWidget);
    s.debugSet(connection: Connection.offline);
    await t.pump();
    // the notice and the title bar
    expect(msText('Hub non raggiungibile'), findsNWidgets(2));
    expect(msButton('Riprova'), findsOneWidget);
    expect(msTextContaining('Nuovo tentativo tra 5 s'), findsOneWidget);
  });

  testWidgets('live activity with the server names', (t) async {
    await pumpApp(t, homeState());
    expect(msTextContaining('ha salvato'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is MsIcon && w.icon == MsIcons.save), findsWidgets);
    expect(msTextContaining('ieri'), findsWidgets);
  });

  testWidgets('non-admins do not see "Nuovo server"', (t) async {
    await pumpApp(t, homeState(admin: false));
    expect(msText('Nuovo server'), findsNothing);
  });

  testWidgets('new server: first the origin, then the required name', (t) async {
    final s = homeState();
    await pumpApp(t, s);
    s.go(const NewServerRoute());
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(NewServerScreen), findsOneWidget);
    await t.tap(msButton('Avanti'));
    await t.pump();
    // without a name you cannot go on
    expect(t.widget<MsButton>(msButton('Avanti')).onPressed, isNull);
    expect(msText('Scrivi un nome'), findsOneWidget);
    await t.enterText(find.byType(EditableText).first, 'Avventura');
    await t.pump();
    expect(s.newServer.name, 'Avventura');
    expect(msText('Scrivi un nome'), findsNothing);
  });

  testWidgets('empty state for admin and member', (t) async {
    final s = testState(setup: (s) => s.debugSet(spaces: const []));
    await pumpApp(t, s);
    expect(msText('Ancora nessun server'), findsOneWidget);
    expect(msText('Crea il primo server'), findsOneWidget);
    s.debugSet(hub: sampleHub(admin: false));
    await t.pump();
    expect(msText('Crea il primo server'), findsNothing);
  });

  testWidgets('sidebar: background prefetch and Ctrl+N for a new server', (t) async {
    await pumpApp(t, homeState());
    expect(msText('In background'), findsOneWidget);
    expect(msTextContaining('Il server parte subito quando premi Gioca.'), findsOneWidget);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyN);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(NewServerScreen), findsOneWidget);
  });

  testWidgets('card: world from the hub, fixed address, last session', (t) async {
    await pumpApp(t, homeState());
    // unlinked servers: in the order of the web hub, from the hub's HEAD
    expect(msMeta(['Minecraft 1.21.1', 'Fabric', '42 mod']), findsOneWidget);
    expect(msMeta(['Minecraft 1.21.1', 'NeoForge', '212 mod']), findsOneWidget);
    // B-DNS-01: you join by the fixed name, not by the host's IP
    expect(msText('zerotier.survival.internal'), findsWidgets);
    expect(msTextContaining('192.0.2.31'), findsNothing);
    // free: who played last, from the session recorded by the hub
    expect(msText('carol ha giocato ieri 22:10'), findsOneWidget);
  });

  testWidgets('without DNS on the hub: you join with the direct IP and the port', (t) async {
    final spaces = homeSpaces();
    final sp = spaces.first;
    spaces[0] = SpaceSummary(
      id: sp.id,
      name: sp.name,
      profile: sp.profile,
      createdAt: sp.createdAt,
      head: sp.head,
      lock: sp.lock,
    );
    final s = homeState()..debugSet(spaces: spaces);
    await pumpApp(t, s);
    expect(msText('192.0.2.31:25565'), findsWidgets);
  });

  testWidgets('disk almost full: "Fai pulizia…" only for admins', (t) async {
    await pumpApp(t, homeState(admin: false));
    expect(msTextContaining('Disco dell\'hub quasi pieno'), findsOneWidget);
    expect(msButton('Pulizia…'), findsNothing);

    await pumpApp(t, homeState());
    await t.tap(msButton('Pulizia…'));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(GcDialog), findsOneWidget);
    expect(msText('Pulizia delle versioni vecchie'), findsOneWidget);
  });

  testWidgets('all the activity: the oldest too, from the hub', (t) async {
    final s = homeState()..debugSet(olderEnd: false);
    await pumpApp(t, s, size: const Size(1280, 1400));
    // only 6 rows in memory, but the hub has more: the button is there
    final older = msButton('Mostra le precedenti');
    await t.ensureVisible(older);
    await t.pump();
    await t.tap(older);
    await t.pump();
    expect(older, findsOneWidget);
    s.debugSet(olderEnd: true);
    await t.pump();
    expect(older, findsNothing);
  });

  testWidgets('new event types with text and badge', (t) async {
    int at(int m) => DateTime.utc(2026, 11, 22, 17, m).millisecondsSinceEpoch;
    final s = homeState()
      ..debugSet(
        events: [
          HubEvent(
            seq: 10,
            ts: at(1),
            type: EventType.stale,
            space: 'avventura',
            data: const {'holder': 'carol', 'lastBeat': 0},
          ),
          HubEvent(
            seq: 11,
            ts: at(2),
            type: EventType.port,
            space: 'survival',
            data: const {'state': 'blocked', 'port': 25565},
          ),
          HubEvent(
            seq: 12,
            ts: at(3),
            type: EventType.restoreFile,
            space: 'survival',
            actor: 'alice',
            data: const {'n': 130, 'restoredFrom': 127, 'path': 'world/region/r.0.0.mca'},
          ),
          HubEvent(
            seq: 13,
            ts: at(4),
            type: EventType.generationDelete,
            space: 'survival',
            actor: 'alice',
            data: const {'n': 90, 'bytes': 3 << 20},
          ),
          HubEvent(
            seq: 14,
            ts: at(5),
            type: EventType.memberRole,
            actor: 'alice',
            data: const {'memberId': 'b2', 'member': 'bob', 'role': 'admin'},
          ),
          HubEvent(seq: 15, ts: at(6), type: EventType.ztnet, data: const {'state': 'error'}),
          HubEvent(seq: 16, ts: at(7), type: EventType.telegramError, data: const {'error': 'x'}),
          HubEvent(
            seq: 17,
            ts: at(8),
            type: EventType.unlock,
            space: 'creativo',
            actor: 'bob',
            data: const {'durationMs': 7500000},
          ),
        ],
      );
    await pumpApp(t, s, size: const Size(1280, 1800));
    await t.ensureVisible(msButton('Mostra le precedenti'));
    await t.pump();
    await t.tap(msButton('Mostra le precedenti'));
    await t.pump();
    expect(msText('Il PC di carol non risponde'), findsOneWidget);
    expect(msText('Porta 25565 chiusa: server non raggiungibile dall\'esterno'), findsOneWidget);
    expect(
      msText('alice ha ripristinato world/region/r.0.0.mca dalla versione 127'),
      findsOneWidget,
    );
    expect(msText('alice ha eliminato la versione 90 (3,0 MB liberati)'), findsOneWidget);
    expect(msText('alice ha reso admin bob'), findsOneWidget);
    expect(msTextContaining('ZTNET non risponde'), findsOneWidget);
    expect(msTextContaining('Invio del bot Telegram non riuscito'), findsOneWidget);
    expect(msText('bob ha chiuso il server dopo 2 h 05 min'), findsOneWidget);
  });

  testWidgets('activity: resuming your own session is not a takeover', (t) async {
    HubEvent force(int seq, Map<String, Object?> data) =>
        HubEvent(seq: seq, ts: 0, type: EventType.force, actor: 'dave', data: data);
    final s = homeState();
    Finder icon(MsIconData i) => find.descendant(
      of: find.byType(ActivityRow),
      matching: find.byWidgetPredicate((w) => w is MsIcon && w.icon == i),
    );
    s.debugSet(
      events: [
        force(3, {'from': 'dave', 'released': true}),
      ],
    );
    await pumpApp(t, s);
    expect(icon(MsIcons.unlock), findsNothing);
    s.debugSet(
      events: [
        force(4, {'from': 'carol'}),
      ],
    );
    await t.pump();
    expect(icon(MsIcons.unlock), findsOneWidget);
  });

  testWidgets('hub out of reach: no Play, but addresses and servers stay', (t) async {
    final s = homeState()..debugSet(connection: Connection.offline);
    await pumpApp(t, s);
    expect(t.widget<MsKey>(msButton('Gioca')).onPressed, isNull);
    expect(t.widget<MsButton>(msButton('Copia indirizzo')).onPressed, isNotNull);
    await t.tap(msText('Creativo').last);
    await t.pump();
    expect(s.route, const ServerRoute('creativo'));
    expect(msText('Hub non raggiungibile'), findsWidgets);
    expect(t.widget<MsKey>(msButton('Gioca')).onPressed, isNull);
  });

  testWidgets('no servers known yet: neither «none» nor an empty activity', (t) async {
    final s = testState(
      setup: (s) => s.debugSet(spaces: const [], connection: Connection.connecting),
    );
    await pumpApp(t, s);
    expect(msText('Ancora nessun server'), findsNothing);
    expect(find.byType(MsSkeleton), findsWidgets);
    expect(msText('Attività'), findsNothing);
  });

  testWidgets('home: golden', (t) async {
    await expectAppGolden(t, 'home', homeState(), size: const Size(1280, 1400));
  });

  testWidgets('empty home: golden', (t) async {
    final s = testState(setup: (s) => s.debugSet(spaces: const []));
    await expectAppGolden(t, 'home_empty', s);
  });

  testWidgets('offline home, light theme: golden', (t) async {
    final s = homeState(fullDisk: false);
    s.config.prefs['theme'] = 'light';
    s.debugSet(connection: Connection.offline);
    await expectAppGolden(t, 'home_offline_light', s, size: const Size(1280, 1400));
  });

  testWidgets('home and sidebar: saving, nothing to join', (t) async {
    Finder lock(String label) =>
        find.byWidgetPredicate((w) => w is MsStateMark && w.label == label);
    final s = homeState();
    await pumpApp(t, s);
    expect(lock('In gioco'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Survival.*, In gioco')), findsOneWidget);
    s.debugSet(spaces: savingSpaces());
    await t.pump();
    expect(lock('In gioco'), findsNothing);
    expect(lock('Caricamento'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Survival.*, Caricamento')), findsOneWidget);
    expect(msButton('Copia indirizzo'), findsNothing);
    expect(msTextContaining('online'), findsNothing);
  });
}
