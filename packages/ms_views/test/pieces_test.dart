// What a person sees, hears and can do with the pieces.
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import 'support/support.dart';

void _nothing() {}

/// The text of every piece of text on the screen, joined.
String said(WidgetTester t) =>
    t.widgetList<RichText>(find.byType(RichText)).map((r) => r.text.toPlainText()).join('\n');

const _preview = GcPreview(
  keep: 20,
  now: 41,
  after: 34,
  bytes: 1 << 30,
  spaces: [
    GcPreviewRow(id: 'survival', name: 'Survival', now: 27, after: 20, bytes: 1 << 30),
    GcPreviewRow(id: 'creative', name: 'Creative', now: 14, after: 14, bytes: 0, ownRules: true),
    GcPreviewRow(id: 'quiet', name: 'Quiet', now: 3, after: 3, bytes: 0),
  ],
);

void main() {
  setUpAll(loadMsFonts);

  group('slab', () {
    Future<void> slab(WidgetTester t, SpaceSummary s, {Me? me = alice, String? note}) =>
        show(t, ServerSlab(space: s, me: me, note: note, onPressed: _nothing));

    testWidgets('says who, for how long and how many', (t) async {
      await slab(t, server(held: lock()));
      expect(said(t), contains('bob for 34 min, 2 online'));
      expect(find.text(breakable('zerotier.survival.internal')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('bob, carol')), findsOneWidget);
      await slab(
        t,
        server(held: lock(who: alice)),
        note: 'Not in this window.',
      );
      expect(said(t), allOf(contains('You for 34 min'), contains('Not in this window.')));
    });

    testWidgets('a server that is not played shows no address and no players', (t) async {
      for (final l in [null, lock(stale: true), lock(upload: true)]) {
        await slab(t, server(held: l));
        expect(find.text(breakable('zerotier.survival.internal')), findsNothing);
        expect(find.byType(MsAvatars), findsNothing);
      }
      expect(said(t), contains('bob, from the app for 34 min'));
      expect(find.text('Uploading'), findsOneWidget);
    });

    testWidgets('free: who played last, who saved last, or nobody', (t) async {
      await slab(
        t,
        server(
          last: SessionRecord(memberId: 'c', name: 'carol', start: 0, end: ago(hours: 20)),
        ),
      );
      expect(said(t), contains('carol played yesterday 22:02'));
      await slab(t, server());
      expect(said(t), contains('bob played today 17:58'));
      await slab(t, server(empty: true));
      expect(said(t), allOf(contains('nobody has played yet'), contains('42 mods, still empty')));
    });

    testWidgets('no signal: for how long, if it is known', (t) async {
      await slab(t, server(held: lock(stale: true)));
      expect(said(t), contains('bob, no signal for 6 min'));
      await slab(t, server(held: lock(stale: true, lastBeat: 0)));
      expect(said(t), contains('bob, no signal'));
      expect(said(t), isNot(contains('no signal for')));
    });

    testWidgets('starting: the address comes later', (t) async {
      await slab(t, server(held: lock(ip: null), dns: null));
      expect(said(t), contains('The address appears when the server is ready.'));
    });

    testWidgets('all of it opens the server, and its buttons do their own', (t) async {
      final done = <String>[];
      await show(
        t,
        ServerSlab(
          space: server(held: lock()),
          onPressed: () => done.add('open'),
          actions: [MsButton(label: 'Copy address', onPressed: () => done.add('copy'))],
        ),
      );
      await t.tap(find.text('Minecraft 1.21.1, Fabric, 42 mods'));
      await t.tap(find.text('Copy address'));
      expect(done, ['open', 'copy']);
      // the same from the keyboard: first the slab, then the button
      for (var i = 0; i < 2; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pump();
      }
      expect(done, ['open', 'copy', 'open', 'copy']);
      expect(
        t.getSemantics(find.bySemanticsLabel('Survival, Playing')),
        isSemantics(isLink: true, hasTapAction: true),
      );
    });

    testWidgets('on a phone the buttons are as wide as the slab, at the bottom', (t) async {
      await show(
        t,
        ServerSlab(
          space: server(held: lock()),
          actions: const [MsButton(label: 'Copy address', onPressed: _nothing)],
        ),
        size: phone,
      );
      final slab = t.getRect(find.byType(MsSlab));
      final button = t.getRect(find.byType(MsButton));
      expect(button.width, slab.width - 32);
      expect(button.top, greaterThan(t.getRect(find.byType(MsAvatars)).bottom));
    });
  });

  group('hero', () {
    Future<void> hero(WidgetTester t, SpaceSummary s, {String? text, String? note}) =>
        show(t, ServerHero(space: s, me: alice, text: text, note: note));

    testWidgets('a sentence and a line for every state', (t) async {
      await hero(t, server(held: lock()));
      expect(find.text('bob is playing'), findsOneWidget);
      expect(find.text('For 34 min, 2 online. Last save 4 min ago.'), findsOneWidget);
      expect(find.text('Minecraft 1.21.1, Fabric 0.16.9, 42 mods'), findsOneWidget);
      await hero(t, server(held: lock(who: alice)));
      expect(find.text('You are playing'), findsOneWidget);
      await hero(t, server(held: lock(upload: true)));
      expect(find.text('bob is uploading'), findsOneWidget);
      expect(find.text(breakable('zerotier.survival.internal')), findsNothing);
      await hero(t, server(held: lock(stale: true)));
      expect(find.text("bob's app is not responding"), findsOneWidget);
      expect(said(t), contains('No signal since 17:56 (6 min ago).'));
      await hero(t, server(held: lock(who: alice, stale: true)));
      expect(find.text('Your previous session is not responding'), findsOneWidget);
    });

    testWidgets('free: what to do and the last save, unless told otherwise', (t) async {
      await hero(t, server(), text: 'Press Play.');
      expect(said(t), allOf(contains('Press Play.'), contains('Last save: bob, 4 min ago')));
      await hero(t, server(), text: 'Press Play.', note: '');
      expect(said(t), isNot(contains('Last save')));
      await hero(t, server(empty: true), text: 'Press Play.');
      expect(said(t), isNot(contains('Last save')));
    });
  });

  testWidgets('where the world is: only without a signal and with a version', (t) async {
    await show(t, WorldWhere(space: server(held: lock(stale: true)), canForce: false));
    expect(
      said(t),
      allOf(
        contains('Everything up to 17:58, saved by bob'),
        contains("Maybe only on bob's PC"),
        contains('If you release the lock, it restarts from the last save.'),
      ),
    );
    for (final s in [
      server(),
      server(held: lock()),
      server(held: lock(stale: true), empty: true),
    ]) {
      await show(t, WorldWhere(space: s, canForce: true));
      expect(find.byType(RichText), findsNothing);
    }
  });

  group('activity', () {
    testWidgets('a save says its kind and size, in both languages', (t) async {
      final e = event(
        EventType.push,
        data: const {
          'kind': 'autosave',
          'stats': {'size': 38 << 20},
        },
      );
      await show(t, ActivityRow(e, server: 'Survival'));
      expect(find.text('18:02, Survival, autosave, 38 MB'), findsOneWidget);
      await show(t, ActivityRow(e, server: 'Survival', showServer: false), strings: it);
      expect(find.text('18:02, salvataggio automatico, 38 MB'), findsOneWidget);
      // one node for a screen reader
      expect(find.bySemanticsLabel(RegExp('bob ha salvato[^]*38 MB')), findsOneWidget);
    });

    testWidgets('filters, rows and older ones', (t) async {
      var filter = ActivityFilter.all;
      var older = 0;
      final events = [
        for (var i = 0; i < 9; i++)
          event(i.isEven ? EventType.push : EventType.lock, seq: 100 - i, minutes: i),
      ];
      Future<void> panel({int limit = activityStep, bool more = false, bool failed = false}) =>
          show(
            t,
            ActivityPanel(
              events: events,
              serverName: (id) => id == 'survival' ? 'Survival' : null,
              filter: filter,
              onFilter: (f) => filter = f,
              onOlder: () => older++,
              limit: limit,
              hasOlder: more,
              failed: failed,
            ),
          );
      await panel();
      expect(find.byType(ActivityRow), findsNWidgets(6));
      await t.tap(find.text('Show older'));
      expect(older, 1);
      await t.tap(find.text('Saves'));
      expect(filter, ActivityFilter.saves);
      await panel();
      expect(find.byType(ActivityRow), findsNWidgets(5));
      expect(find.text('Show older'), findsNothing);
      // the hub has more
      await panel(more: true, failed: true);
      expect(find.text('Show older'), findsOneWidget);
      expect(find.text('Unable to read older activity.'), findsOneWidget);
      filter = ActivityFilter.admin;
      await panel();
      expect(find.text('No activity yet.'), findsOneWidget);
    });
  });

  group('versions', () {
    testWidgets('a row reads as one button, with its chip', (t) async {
      var n = 0;
      await show(t, VersionRow(version(), current: true, selected: true, onPressed: () => n++));
      await t.tap(find.text('Autosave'));
      expect(n, 1);
      expect(
        t.getSemantics(
          find.bySemanticsLabel(
            '#128, Autosave, bob, today 17:58, 900 MB, 43 files changed, Current',
          ),
        ),
        isSemantics(isButton: true, isSelected: true),
      );
    });

    testWidgets('one chip at most: damage comes before current', (t) async {
      await show(
        t,
        VersionRow(
          version(damaged: const [DamagedFile(path: 'world/level.dat', bad: 1, total: 1)]),
          current: true,
        ),
      );
      expect(find.text('1 damaged file'), findsOneWidget);
      expect(find.text('Current'), findsNothing);
    });

    testWidgets('its buttons stay on their own, and a restored file is named', (t) async {
      final done = <String>[];
      await show(
        t,
        VersionRow(
          version(kind: GenerationKind.restore, from: 3, path: 'world/level.dat'),
          onPressed: () => done.add('open'),
          trailing: MsButton(label: 'Download zip', onPressed: () => done.add('zip')),
        ),
      );
      expect(said(t), contains('world/level.dat'));
      await t.tap(find.text('Download zip'));
      await t.tap(find.text('bob, today 17:58'));
      expect(done, ['zip', 'open']);
      expect(find.bySemanticsLabel('Download zip'), findsOneWidget);
    });

    testWidgets('restore: off with the reason while someone holds the server', (t) async {
      var yes = 0;
      Future<void> dialog(LockHolder? l) => show(
        t,
        RestoreDialog(
          space: server(held: l),
          version: version(n: 41),
          onConfirm: () => yes++,
          onCancel: _nothing,
        ),
      );
      await dialog(lock());
      expect(said(t), contains('bob is playing on Survival.'));
      await t.tap(find.text('Restore as #129'), warnIfMissed: false);
      expect(yes, 0);
      await dialog(lock(upload: true));
      expect(said(t), contains('bob is uploading Survival.'));
      for (final l in [null, lock(stale: true)]) {
        await dialog(l);
        expect(find.byType(MsAlert), findsNothing);
        await t.tap(find.text('Restore as #129'));
      }
      expect(yes, 2);
    });
  });

  group('how to join', () {
    testWidgets('copy', (t) async {
      var n = 0;
      await show(
        t,
        CopyBox(label: 'Address', value: 'a.b', copyLabel: 'Copy address', onCopy: () => n++),
      );
      await t.tap(find.bySemanticsLabel('Copy address'));
      expect(n, 1);
    });

    testWidgets('a long address goes to a new line after a dot, and is said whole', (t) async {
      const address = 'zerotier.aratherlongname.minesync.internal';
      final held = server(held: lock(), dns: address);
      for (final piece in <Widget>[
        const CopyBox(label: 'Address', value: address, copyLabel: 'Copy', onCopy: _nothing),
        ServerHero(space: held),
        ServerSlab(space: held, onPressed: _nothing),
      ]) {
        await show(t, piece, width: 320);
        final p = t.renderObject<RenderParagraph>(
          find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText().replaceAll('\u200B', '') == address,
          ),
        );
        final text = p.text.toPlainText();
        var lines = 1;
        for (var i = 1; i < text.length; i++) {
          double y(int at) => p.getOffsetForCaret(TextPosition(offset: at), Rect.zero).dy;
          if (y(i) <= y(i - 1)) continue;
          lines++;
          expect('.\u200B', contains(text[i - 1]), reason: '$piece: $text');
        }
        expect(lines, greaterThan(1), reason: '$piece');
        expect(find.bySemanticsLabel(RegExp(RegExp.escape(address))), findsOneWidget);
      }
    });

    testWidgets('port: tested again, but not while testing or where it is off', (t) async {
      var n = 0;
      Future<void> row(PortState s, {bool testing = false, bool here = false}) => show(
        t,
        PortCheckRow(
          check: PortCheck(state: s, port: 25570, checkedAt: ago(minutes: 1)),
          testing: testing,
          here: here,
          onRetry: () => n++,
        ),
      );
      final button = find.bySemanticsLabel('Run the port test again');
      await row(PortState.reachable);
      expect(find.text('port 25570 tested by the hub 1 min ago'), findsOneWidget);
      await t.tap(button);
      expect(n, 1);
      await row(PortState.blocked, here: true);
      expect(said(t), contains('port 25570 on this PC'));
      await row(PortState.reachable, testing: true);
      expect(find.text('Testing the port…'), findsOneWidget);
      await t.tap(button, warnIfMissed: false);
      await row(PortState.pending);
      await t.tap(button, warnIfMissed: false);
      expect(n, 1);
      await row(PortState.off);
      expect(button, findsNothing);
      expect(said(t), contains('turned off in Admin, Sessions'));
    });

    testWidgets('who is online', (t) async {
      await show(
        t,
        MsStack(
          children: [
            const OnlineCount(2, max: 10),
            OnlineRow(
              'bob',
              isHost: true,
              isMe: true,
              since: now.subtract(const Duration(minutes: 34)),
            ),
            const OnlineRow('carol'),
          ],
        ),
      );
      expect(find.bySemanticsLabel('2 online of 10'), findsOneWidget);
      expect(find.text('you, host, for 34 min'), findsOneWidget);
    });
  });

  testWidgets('mod: side, notes, and off but still opening its detail', (t) async {
    var n = 0;
    await show(
      t,
      ModRow(
        name: 'our-tweaks.jar',
        version: '1.0',
        side: 'client',
        notes: const ['new'],
        enabled: false,
        onPressed: () => n++,
      ),
    );
    expect(find.text('1.0, players only, new, disabled'), findsOneWidget);
    await t.tap(find.text('our-tweaks'));
    expect(n, 1);
    // needed everywhere, or a side unknown to this version: nothing to say
    for (final side in ['both', 'later', null]) {
      await show(t, ModRow(name: 'Create', version: '6.0', side: side));
      expect(find.text('6.0'), findsOneWidget);
    }
  });

  testWidgets('hub out of reach: the reason, the seconds, try again', (t) async {
    var n = 0;
    await show(t, OfflineNotice(inApp: true, retryIn: 12, onRetry: () => n++));
    expect(said(t), allOf(contains('The worlds on this PC are safe.'), contains('in 12 s.')));
    // the seconds are not read one by one
    expect(find.bySemanticsLabel(RegExp('12 s')), findsNothing);
    await t.tap(find.text('Try again'));
    expect(n, 1);
    await show(t, OfflineNotice(inApp: false, retryIn: null, onRetry: () => n++));
    expect(said(t), contains('The data shown is the last received.'));
    await t.tap(find.byType(MsButton), warnIfMissed: false);
    expect(n, 1);
  });

  testWidgets('connection', (t) async {
    await show(
      t,
      const MsStack(
        children: [
          HubConnection(link: HubLink.online, hub: 'Homelab', latencyMs: 42),
          HubConnection(link: HubLink.online, latencyMs: 7),
          HubConnection(link: HubLink.online),
          HubConnection(link: HubLink.connecting),
          HubConnection(link: HubLink.offline),
        ],
      ),
    );
    for (final text in ['Homelab, 42 ms', '7 ms', 'Online', 'Connecting…', 'Hub not reachable']) {
      expect(find.text(text), findsOneWidget);
    }
    // only the icon, which still says it
    await show(t, const HubConnection(link: HubLink.offline, compact: true));
    expect(find.text('Hub not reachable'), findsNothing);
    expect(find.bySemanticsLabel('Hub not reachable'), findsOneWidget);
  });

  group('confirmations', () {
    testWidgets('force and play: two steps, live or not', (t) async {
      var got = await showAsk(t, (c) => confirmForcePlay(c, server(held: lock())));
      expect(find.text('Step 1 of 2, admins only'), findsOneWidget);
      expect(said(t), contains('bob is playing right now, with 1 other player.'));
      await t.tap(find.text('Continue…'));
      await t.pumpAndSettle();
      expect(find.text('Step 2 of 2'), findsOneWidget);
      // Esc goes one step back, Cancel closes
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Force Survival?'), findsOneWidget);
      await t.tap(find.text('Continue…'));
      await t.pumpAndSettle();
      await t.tap(find.text('Force and play'));
      await t.pumpAndSettle();
      expect(got, [true]);

      got = await showAsk(t, (c) => confirmForcePlay(c, server(held: lock(stale: true))));
      expect(find.text('Step 1 of 2'), findsOneWidget);
      expect(said(t), contains("bob's app is not responding for 6 min."));
      await t.tap(find.text('Continue…'));
      await t.pumpAndSettle();
      await t.tap(find.text("Don't force"));
      await t.pumpAndSettle();
      expect(got, [false]);
      // an upload is not a game
      await showAsk(t, (c) => confirmForcePlay(c, server(held: lock(upload: true))));
      expect(said(t), contains('bob is uploading from the app.'));
      expect(said(t), isNot(contains('play')));
      await t.tap(find.text('Continue…'));
      await t.pumpAndSettle();
      expect(said(t), contains('the upload stops immediately'));
      // nothing to force
      expect(await showAsk(t, (c) => confirmForcePlay(c, server())), [false]);
    });

    testWidgets('force the release in two steps, release in one', (t) async {
      var got = await showAsk(t, (c) => confirmForceRelease(c, server(held: lock())));
      expect(said(t), contains('bob is hosting with 2 online.'));
      await t.tap(find.text('Continue…'));
      await t.pumpAndSettle();
      await t.tap(find.text('Force release'));
      await t.pumpAndSettle();
      expect(got, [true]);
      got = await showAsk(t, (c) => confirmRelease(c, server(held: lock(stale: true))));
      expect(find.text("Release bob's lock?"), findsOneWidget);
      await t.tap(find.text('Release the lock'));
      await t.pumpAndSettle();
      expect(got, [true]);
      await showAsk(
        t,
        (c) => confirmRelease(
          c,
          server(held: lock(who: alice, stale: true)),
          me: alice,
        ),
      );
      expect(find.text('Release your lock?'), findsOneWidget);
    });

    testWidgets('cleanup: one server or all', (t) async {
      final got = await showAsk(
        t,
        (c) => confirmCleanup(c, space: server(), keep: 20, preview: _preview),
      );
      expect(said(t), allOf(contains('Clean up Survival?'), contains('7 are deleted')));
      await t.tap(find.text('Clean up now'));
      await t.pumpAndSettle();
      expect(got, [true]);
      await showAsk(t, (c) => confirmCleanup(c, keep: 20, preview: _preview));
      expect(find.text('Clean up every server?'), findsOneWidget);
    });
  });

  group('cleanup form', () {
    Future<(TextEditingController, List<int?>, List<int>)> form(
      WidgetTester t, {
      SpaceSummary? space,
      GcPreview? preview = _preview,
      String? error,
      bool button = true,
    }) async {
      final c = TextEditingController(text: '20');
      addTearDown(c.dispose);
      final keeps = <int?>[];
      final cleans = <int>[];
      await show(
        t,
        CleanupForm(
          space: space,
          controller: c,
          preview: preview,
          error: error,
          showButton: button,
          onKeep: keeps.add,
          onClean: () => cleans.add(1),
        ),
      );
      return (c, keeps, cleans);
    }

    testWidgets('says what it deletes, and for which servers', (t) async {
      final (_, _, cleans) = await form(t);
      expect(
        said(t),
        allOf(
          contains('Would delete 7 versions, about 1.0 GB.'),
          contains('from 27 to 20 versions, 1.0 GB'),
          contains('14 versions, own rules'),
          isNot(contains('Quiet')),
        ),
      );
      await t.tap(find.text('Clean up every server…'));
      expect(cleans, hasLength(1));
      await form(t, space: server());
      expect(find.text('Clean up Survival…'), findsOneWidget);
      expect(find.byType(MsFacts), findsNothing);
    });

    testWidgets('a number the hub refuses, or one not counted yet, does nothing', (t) async {
      final (_, keeps, cleans) = await form(t);
      await t.enterText(find.byType(EditableText), '0');
      await t.pump();
      expect(find.text('Enter a number from 1 to 10000'), findsOneWidget);
      await t.tap(find.text('Clean up every server…'), warnIfMissed: false);
      // the preview is still that of 20
      await t.enterText(find.byType(EditableText), '5');
      await t.pump();
      expect(find.text('Counting what can be removed…'), findsOneWidget);
      await t.tap(find.text('Clean up every server…'), warnIfMissed: false);
      expect(keeps, [null, 5]);
      expect(cleans, isEmpty);
    });

    testWidgets('nothing to delete, an error, no button', (t) async {
      await form(
        t,
        space: server(id: 'quiet', name: 'Quiet'),
      );
      expect(find.text('No versions to delete with this choice.'), findsOneWidget);
      await form(t, preview: null, error: 'No answer');
      expect(find.text('No answer'), findsOneWidget);
      await form(t, button: false);
      expect(find.byType(MsButton), findsNothing);
    });
  });

  testWidgets('a custom icon takes the place of the drawing', (t) async {
    final image = MemoryImage(Uint8List(0));
    await show(
      t,
      MsStack(
        children: [
          ServerSlab(space: server(), image: image),
          ServerHero(space: server(), image: image),
        ],
      ),
    );
    expect(t.widgetList<MsTile>(find.byType(MsTile)).every((x) => x.image == image), isTrue);
    t.takeException(); // the picture is empty: the drawing stays
  });

  // nothing overflows: a RenderFlex that does fails the test
  for (final strings in [en, it]) {
    for (final size in [phone, desktop]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('${strings.lang.name}, ${size.width.round()} wide, text at $scale', (t) async {
          const name = 'The very long name of a server that everybody in the group likes';
          const who = Me(id: 'z', name: 'someone_with_a_name_of_24', admin: false);
          final servers = [
            for (final l in [null, lock(), lock(who: who, stale: true), lock(upload: true)])
              server(name: name, held: l),
          ];
          const buttons = [
            MsButton(label: 'Download zip', icon: MsIcons.download, onPressed: _nothing),
            MsButton(label: 'Release the lock…', icon: MsIcons.unlock, onPressed: _nothing),
          ];
          await show(
            t,
            MsStack(
              children: [
                for (final s in servers) ...[
                  ServerSlab(space: s, actions: buttons, onPressed: _nothing),
                  ServerHero(space: s, actions: buttons),
                  WorldWhere(space: s, canForce: true),
                ],
                ActivityPanel(
                  events: [for (final (i, x) in EventType.all.indexed) event(x, seq: i)],
                  serverName: (_) => name,
                  filter: ActivityFilter.all,
                  onFilter: (_) {},
                  onOlder: _nothing,
                  limit: 100,
                  hasOlder: true,
                ),
                MsList(
                  children: [
                    VersionRow(
                      version(n: 12345, author: who.name),
                      current: true,
                      onPressed: _nothing,
                      trailing: buttons.first,
                    ),
                    const CopyBox(
                      label: 'Address',
                      value: 'zerotier.a-very-long-name-of-a-server.internal',
                      copyLabel: 'Copy',
                      onCopy: _nothing,
                    ),
                    for (final p in PortState.values)
                      PortCheckRow(
                        check: PortCheck(state: p),
                        onRetry: _nothing,
                      ),
                    OnlineRow(who.name, isHost: true, since: now),
                    const ModRow(name: '$name.jar', version: '1.0', side: 'server'),
                    CleanupForm(
                      controller: TextEditingController(text: '20'),
                      preview: _preview,
                      onKeep: (_) {},
                      onClean: _nothing,
                    ),
                  ],
                ),
                const OfflineNotice(inApp: true, retryIn: 12, onRetry: _nothing),
                const HubConnection(link: HubLink.online, hub: name, latencyMs: 42),
              ],
            ),
            size: size,
            strings: strings,
            textScale: scale,
          );
          expect(t.takeException(), isNull);
          final held = servers[1];
          for (final ask in [
            (BuildContext c) => confirmForcePlay(c, held),
            (BuildContext c) => confirmForceRelease(c, held),
            (BuildContext c) => confirmCleanup(c, space: held, keep: 20, preview: _preview),
          ]) {
            await showAsk(t, ask, size: size, strings: strings, textScale: scale);
            expect(find.byType(MsDialog), findsOneWidget);
            expect(t.takeException(), isNull);
          }
        });
      }
    }
  }
}
