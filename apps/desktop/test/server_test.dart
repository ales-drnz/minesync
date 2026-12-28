// Server detail: «Play» panel by lock state, on this PC (local copy, Java),
// transfer and outcomes, actions, double confirmation to force.
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show RichText, Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/l10n/l10n.dart';
import 'package:minesync_desktop/src/screens/errors.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:minesync_desktop/src/state/space_types.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'home_test.dart' show homeSpaces;
import 'home_test.dart' show savingSpaces;
import 'support/app_harness.dart';
import 'support/finders.dart';
import 'support/space_fakes.dart';

const _folder = '/tmp/mondi/creativo';

const _layout = ServerLayout(
  workDir: _folder,
  label: 'run.sh',
  launch: ScriptLaunch('/tmp/mondi/creativo/run.sh', kind: ScriptKind.posix),
  loader: 'fabric',
  loaderVersion: '0.16.9',
  mcVersion: '1.21.1',
);

List<GenerationSummary> _history() {
  GenerationSummary g(int n, String who, GenerationKind kind, int hour, {int? from}) =>
      GenerationSummary(
        n: n,
        parent: n - 1,
        digest: n.toRadixString(16).padLeft(64, '0'),
        authorId: who,
        author: who,
        message: '',
        ts: DateTime.utc(2026, 11, 22, hour).millisecondsSinceEpoch,
        kind: kind,
        stats: GenerationStats(files: 1200, size: 900 << 20, added: n % 3, changed: n % 7 + 2),
        restoredFrom: from,
      );
  return [
    g(57, 'carol', GenerationKind.push, 17),
    g(56, 'bob', GenerationKind.restore, 15, from: 54),
    g(55, 'carol', GenerationKind.autosave, 12),
    g(54, 'alice', GenerationKind.push, 9),
  ];
}

/// "Creativo" server, linked and two versions behind, old Java chosen for
/// this server.
AppState serverState({
  String route = 'creativo',
  String folder = _folder,
  bool admin = true,
  Transfer? transfer,
  SpaceOutcome? outcome,
}) => testState(
  setup: (s) {
    s.debugSet(
      spaces: homeSpaces(),
      hub: sampleHub(admin: admin),
      route: ServerRoute(route),
    );
    s.config.links['creativo'] = folder;
    s.config.prefs['server.creativo.java'] = sampleJavas[1].path;
    s
        .spaceState('creativo')
        .debugSet(
          baseN: 55,
          scan: const LocalScan(exists: true, layout: _layout, mods: 42),
          javas: sampleJavas,
          pending: const PendingDownload(files: 2),
          history: _history(),
          transfer: transfer,
          outcome: outcome,
        );
  },
);

const _download = Transfer(
  op: SpaceOp.pull,
  phase: 'download',
  done: 14 << 20,
  total: 22 << 20,
  files: 41,
  totalFiles: 58,
  bytesPerSecond: 3.1 * (1 << 20),
  target: 57,
);

void main() {
  setUpAll(loadFonts);

  testWidgets('free: Gioca opens the session in the server page', (t) async {
    final s = serverState();
    await pumpApp(t, s);
    expect(msText('Nessuno sta giocando'), findsOneWidget);
    // beside «Play», only when there is something to wait for
    expect(msText('Ultimo salvataggio: carol, 34 min fa. 2 file da scaricare.'), findsOneWidget);
    // no «Session» tab: the session takes the place of the overview
    expect(msText('Sessione'), findsNothing);
    await t.tap(msButton('Gioca'));
    await t.pump(const Duration(seconds: 1));
    expect(s.route, const ServerRoute('creativo'));
  });

  testWidgets('on this PC: copy behind, Java too old with the right one at hand', (t) async {
    final s = serverState();
    await pumpApp(t, s);
    expect(msText('Indietro di 2 versioni'), findsOneWidget);
    expect(msText('2 file da scaricare'), findsWidgets);
    expect(msText('Java 17 è troppo vecchio per questo modpack'), findsOneWidget);
    await t.ensureVisible(msButton('Usa Java 21'));
    await t.pump();
    await t.tap(msButton('Usa Java 21'));
    await t.pump();
    expect(s.config.prefs['server.creativo.java'], sampleJavas[0].path);
    expect(msText('Java 17 è troppo vecchio per questo modpack'), findsNothing);
  });

  testWidgets('on this PC: a long path wraps instead of ending with an ellipsis', (t) async {
    const long =
        '/tmp/mondi/server-condivisi-con-alice-bob-carol-e-dave/survival-stagione-tre/'
        'copia-locale-di-questo-pc/mondo';
    await pumpApp(t, serverState(folder: long), size: const Size(1000, 1400));
    final text = msText(long);
    expect(text, findsOneWidget);
    // no line limit: the whole text, on several lines
    expect(t.widget<Text>(text).maxLines, isNull);
    final para = t.renderObject<RenderParagraph>(
      find.descendant(of: text, matching: find.byType(RichText)),
    );
    expect(para.didExceedMaxLines, isFalse);
    expect(para.size.height, greaterThan(24 * 1.5));
    // and it all stays in the row: «Change» beside it, inside the panel
    expect(t.getRect(text).right, lessThan(t.getRect(msButton('Cambia').first).left));
  });

  testWidgets('on this PC: memory and automatic shutdown of this server', (t) async {
    final s = serverState();
    await pumpApp(t, s);
    // the bar is always there, off while the switch is off: the panel
    // does not change height
    MsSlider slider() => t.widget<MsSlider>(find.byType(MsSlider));
    expect(slider().onChanged, isNull);
    Finder sw(String label) =>
        find.byWidgetPredicate((w) => w is MsSwitch && w.semanticLabel == label);
    await t.ensureVisible(sw('Imposta la memoria manualmente'));
    await t.tap(sw('Imposta la memoria manualmente'));
    await t.pump();
    expect(ServerPrefs.fromPrefs(s.config.prefs, 'creativo').xmxMiB, 6144);
    expect(slider().onChanged, isNotNull);
    await t.ensureVisible(sw('Arresto automatico senza giocatori'));
    await t.pump();
    await t.tap(sw('Arresto automatico senza giocatori'));
    await t.pump();
    expect(ServerPrefs.fromPrefs(s.config.prefs, 'creativo').autostop, isFalse);
  });

  testWidgets('«Altro»: download, upload, verify and folder in a menu', (t) async {
    final s = serverState();
    await pumpApp(t, s);
    // no more panels repeating the History or the hub data
    expect(msText('Storia recente'), findsNothing);
    await t.tap(msButton('Altro'));
    await t.pump();
    for (final label in [
      'Scarica dall\'hub',
      'Carica sull\'hub',
      'Verifica integrità',
      'Apri cartella',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(find.bySemanticsLabel('Verifica integrità'), findsNothing);
  });

  testWidgets('transfer: phase, file, bytes, speed and time remaining', (t) async {
    await pumpApp(t, serverState(transfer: _download));
    expect(msText('Download degli aggiornamenti (41 di 58 file)'), findsOneWidget);
    expect(msText('63%'), findsOneWidget);
    expect(msText('14 MB di 22 MB, 3,1 MB/s'), findsOneWidget);
    expect(msText('Mancano circa 2 s'), findsOneWidget);
  });

  testWidgets('local changes: it offers to upload them', (t) async {
    final s = serverState(
      outcome: const OpFailed(
        SpaceOp.pull,
        SyncException(SyncErrorKind.dirtyLocal, changed: ['world/level.dat']),
      ),
    );
    await pumpApp(t, s);
    expect(msText('Modifiche non salvate su questo PC'), findsOneWidget);
    expect(msButton('Carica le modifiche locali'), findsOneWidget);
    await t.tap(msButton('Chiudi'));
    await t.pump();
    expect(s.spaceState('creativo').outcome, isNull);
  });

  testWidgets('hub error translated', (t) async {
    await pumpApp(
      t,
      serverState(outcome: const OpFailed(SpaceOp.push, SyncException(SyncErrorKind.hubDiskFull))),
    );
    expect(msText('Caricamento non riuscito'), findsOneWidget);
    expect(msText('Spazio esaurito sull\'hub: avvisa l\'amministratore'), findsOneWidget);
  });

  testWidgets('another is playing: address to copy, notify me, force only for admins', (t) async {
    final s = serverState(route: 'survival');
    await pumpApp(t, s);
    expect(msText('bob sta giocando'), findsWidgets);
    // fixed hub address with «Copy», in the top panel
    expect(msText('zerotier.survival.internal'), findsOneWidget);
    expect(msButton('Copia indirizzo'), findsOneWidget);
    // forcing (admin) is in the «More» menu
    await t.tap(msButton('Altro'));
    await t.pump();
    expect(find.bySemanticsLabel('Forza e gioca…'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    // in place of the disabled «Play»: «Notify when free»
    await t.tap(msButton('Avvisa quando è libero'));
    await t.pump();
    expect(s.notifyWhenFree('survival'), isTrue);
    expect(msButton('Avviso attivo'), findsOneWidget);

    final m = serverState(route: 'survival', admin: false);
    await pumpApp(t, m);
    await t.tap(msButton('Altro'));
    await t.pump();
    expect(find.bySemanticsLabel('Forza e gioca…'), findsNothing);
  });

  testWidgets('one\'s own hung session: «Riprendi», without confirmations', (t) async {
    final s = serverState(route: 'avventura');
    // the lock that does not answer belongs to this user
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
                  lock: LockHolder(
                    memberId: sampleMe.id,
                    name: sampleMe.name,
                    since: 0,
                    lastBeat: 0,
                    stale: true,
                    info: const LockInfo(action: 'play'),
                  ),
                )
              : sp,
      ],
    );
    await pumpApp(t, s);
    expect(msText('La tua sessione precedente non risponde'), findsWidgets);
    expect(msButton('Riprendi'), findsOneWidget);
    expect(msButton('Forza e gioca…'), findsNothing);
  });

  testWidgets('stale: times of today without the day, of another day with the day', (t) async {
    final s = serverState(route: 'avventura');
    await pumpApp(t, s);
    expect(
      msText(
        'Nessun segnale dalle 17:58 (6 min fa). Possibile chiusura anomala o perdita di rete.',
      ),
      findsOneWidget,
    );
    expect(msText('Tutto fino alle 17:30, salvato da bob'), findsOneWidget);
    // save and last signal from yesterday: the time alone would be ambiguous
    final yesterday = DateTime.utc(2026, 11, 21, 12).millisecondsSinceEpoch;
    s.debugSet(
      spaces: [
        for (final sp in s.spaces)
          sp.id == 'avventura'
              ? SpaceSummary(
                  id: sp.id,
                  name: sp.name,
                  profile: sp.profile,
                  createdAt: sp.createdAt,
                  head: GenerationSummary.fromJson({...sp.head!.toJson(), 'ts': yesterday}),
                  lock: LockHolder.fromJson({...sp.lock!.toJson(), 'lastBeat': yesterday + 60000}),
                )
              : sp,
      ],
    );
    await t.pump();
    expect(
      msText('Nessun segnale dalle 12:01 di ieri. Possibile chiusura anomala o perdita di rete.'),
      findsOneWidget,
    );
    expect(msText('Tutto fino alle 12:00 di ieri, salvato da bob'), findsOneWidget);
    expect(msText('Gli ultimi minuti di gioco dopo le 12:00 di ieri'), findsOneWidget);
    // also in the two confirmations to force
    await t.tap(msButton('Forza e gioca…'));
    await t.pump(const Duration(seconds: 1));
    expect(msText('tutto fino all\'ultimo salvataggio, delle 12:00 di ieri'), findsOneWidget);
    await t.tap(msButton('Continua…'));
    await t.pump(const Duration(seconds: 1));
    expect(msText('12:00 di ieri'), findsOneWidget);
    await t.tap(msButton('Non forzare'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  });

  test('every hub error is in the language of the app, never the raw message', () {
    for (final lang in Lang.values) {
      final s = AppStrings(lang);
      for (final c in ErrorCode.values) {
        expect(
          errorText(s, ApiError(c, 'raw message')),
          s.errors.api(c, const {}),
          reason: '$lang ${c.wire}',
        );
      }
    }
  });

  testWidgets('stale: double confirmation before forcing', (t) async {
    final s = serverState(route: 'avventura');
    await pumpApp(t, s);
    expect(msText('L\'app di carol non risponde'), findsWidgets);
    await t.tap(msButton('Forza e gioca…'));
    await t.pump(const Duration(seconds: 1));
    expect(msText('Forzare Avventura?'), findsOneWidget);
    await t.tap(msButton('Continua…'));
    await t.pump(const Duration(seconds: 1));
    expect(msText('Forzare e giocare?'), findsOneWidget);
    await t.tap(msButton('Non forzare'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(msText('Forzare e giocare?'), findsNothing);
    expect(s.route, const ServerRoute('avventura'));
  });

  testWidgets('not linked: the folder under ~/MineSync is proposed', (t) async {
    final s = serverState(route: 'survival');
    await pumpApp(t, s);
    // the proposed folder, used by the first «Play»; changed from «Change»
    expect(msText('~/MineSync/survival'), findsOneWidget);
    expect(msText('Il server viene scaricato qui al primo avvio.'), findsOneWidget);
  });

  testWidgets('server gone from the hub', (t) async {
    await pumpApp(t, serverState(route: 'nessuno'));
    expect(msText('Questo server è stato eliminato dall\'hub'), findsOneWidget);
  });

  testWidgets('free server with transfer: golden', (t) async {
    await expectAppGolden(
      t,
      'server_free',
      serverState(transfer: _download),
      size: const Size(1280, 1560),
    );
  });

  testWidgets('server in game: golden', (t) async {
    await expectAppGolden(
      t,
      'server_playing',
      serverState(route: 'survival'),
      size: const Size(1280, 1400),
    );
  });

  testWidgets('stale server: golden', (t) async {
    await expectAppGolden(
      t,
      'server_stale',
      serverState(route: 'avventura'),
      size: const Size(1280, 1400),
    );
  });

  testWidgets('force and play from the «Altro» menu with the mouse: the first confirmation opens', (
    t,
  ) async {
    final s = serverState(route: 'survival');
    await pumpApp(t, s);
    await t.tap(msButton('Altro'));
    await t.pump();
    await t.tap(find.bySemanticsLabel('Forza e gioca…'));
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
    expect(msButton('Continua…'), findsOneWidget);
  });

  testWidgets('server page: who is saving, and a notice when it is free', (t) async {
    final s = serverState(route: 'survival')..debugSet(spaces: savingSpaces());
    await pumpApp(t, s);
    // the page and the sidebar
    expect(msText('${homeSpaces().first.lock!.name} sta caricando'), findsNWidgets(2));
    expect(msTextContaining('sta giocando su'), findsNothing);
    expect(msText('${homeSpaces().first.lock!.name} sta giocando'), findsNothing);
    expect(msButton('Copia indirizzo'), findsNothing);
    expect(msButton('Gioca'), findsNothing);
    await t.tap(msButton('Avvisa quando è libero'));
    await t.pump();
    expect(s.notifyWhenFree('survival'), isTrue);
  });

  testWidgets('own upload: not «started under your name»', (t) async {
    final s = serverState(route: 'survival')..debugSet(spaces: savingSpaces(who: sampleMe));
    await pumpApp(t, s);
    expect(msTextContaining('Avviato a tuo nome'), findsNothing);
    // the page and the sidebar
    expect(msText('Stai caricando'), findsNWidgets(2));
  });

  testWidgets('own upload: nothing to wait for, to force or to play over', (t) async {
    final s = serverState(route: 'survival')..debugSet(spaces: savingSpaces(who: sampleMe));
    await pumpApp(t, s);
    expect(msText('Stai caricando'), findsNWidgets(2));
    expect(msButton('Avvisa quando è libero'), findsNothing);
    expect(msButton('Gioca'), findsNothing);
    await t.tap(find.bySemanticsLabel(ServerStrings.of(Lang.it).more).first);
    await t.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Forza e gioca…'), findsNothing);
  });

  testWidgets('own upload that looks interrupted while it still runs here: no Play', (t) async {
    final s = serverState(route: 'survival');
    s.debugSet(
      spaces: [
        for (final x in savingSpaces(who: sampleMe))
          x.id == 'survival'
              ? SpaceSummary.fromJson({
                  ...x.toJson(),
                  'lock': {...x.lock!.toJson(), 'stale': true},
                })
              : x,
      ],
    );
    s.modpack('survival').debugSet(applyState: const Applying('upload'));
    await pumpApp(t, s);
    final resume = find.byWidgetPredicate(
      (w) => w is MsKey && w.label == ServerStrings.of(Lang.it).resume,
    );
    expect(t.widget<MsKey>(resume).onPressed, isNull);
  });
}
