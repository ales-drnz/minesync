// Texts shared by the app and the web hub: one wording and one format for both,
// complete in the two languages.
import 'package:ms_l10n/ui.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:test/test.dart';

HubEvent _event(String type, [Map<String, Object?> data = const {}, String? space = 'survival']) =>
    HubEvent(seq: 1, ts: 0, type: type, space: space, actor: 'alice', data: data);

GenerationSummary _gen(
  GenerationKind kind, {
  int n = 41,
  String message = '',
  int? from,
  String? path,
}) => GenerationSummary(
  n: n,
  parent: n - 1,
  digest: '',
  authorId: 'a',
  author: 'alice',
  message: message,
  ts: 0,
  kind: kind,
  stats: GenerationStats.fromJson(const {
    'files': 1,
    'size': 1,
    'added': 0,
    'changed': 0,
    'removed': 0,
  }),
  restoredFrom: from,
  restoredPath: path,
);

void main() {
  final it = UiStrings(Lang.it);
  final en = UiStrings(Lang.en);

  group('formats', () {
    test('sizes in MB, never MiB', () {
      expect(it.fmt.size(512), '512 B');
      expect(it.fmt.size(300 << 20), '300 MB');
      expect(it.fmt.size(31 << 30), '31 GB');
      expect(it.fmt.size(1900 << 20), '1,9 GB');
      expect(en.fmt.size(1900 << 20), '1.9 GB');
      expect(it.fmt.memory(6144), '6 GB');
      expect(it.fmt.memory(6656), '6,5 GB');
      expect(en.fmt.memory(6656), '6.5 GB');
    });

    test('durations, time left, countdown', () {
      expect(it.fmt.duration(const Duration(minutes: 74)), '1 h 14 min');
      expect(it.fmt.duration(const Duration(minutes: 125)), '2 h 05 min');
      expect(it.fmt.timeLeft(const Duration(milliseconds: 200)), '1 s');
      expect(it.fmt.timeLeft(const Duration(seconds: 45)), '45 s');
      expect(it.fmt.timeLeft(const Duration(seconds: 61)), '2 min');
      expect(it.fmt.timeLeft(const Duration(seconds: 5400)), '1 h 30 min');
      expect(it.fmt.countdown(const Duration(seconds: 249)), '04:09');
      expect(it.fmt.countdown(const Duration(seconds: -3)), '00:00');
    });

    test('ago, when, clock', () {
      final now = DateTime(2026, 11, 22, 18); // Sunday
      expect(it.fmt.ago(DateTime(2026, 11, 22, 17, 56), now), '4 min fa');
      expect(en.fmt.ago(DateTime(2026, 11, 22, 17, 56), now), '4 min ago');
      expect(it.fmt.when(DateTime(2026, 11, 21, 22, 47), now), 'ieri 22:47');
      expect(it.fmt.eventTime(DateTime(2026, 11, 22, 17, 52), now), '17:52');
      expect(it.fmt.clockSeconds(DateTime(2026, 11, 22, 9, 5, 7)), '09:05:07');
      expect(it.fmt.clockAgo(DateTime(2026, 11, 22, 17, 57), now), '17:57 (3 min fa)');
      expect(it.fmt.clockAgo(DateTime(2026, 11, 21, 22, 47), now), 'ieri 22:47');
      expect(it.fmt.clockOn(DateTime(2026, 11, 22, 9, 5), now), '09:05');
      expect(it.fmt.clockOn(DateTime(2026, 11, 21, 23, 10), now), '23:10 di ieri');
      expect(it.fmt.clockOn(DateTime(2026, 11, 17, 8), now), '08:00 di martedì');
      expect(it.fmt.clockOn(DateTime(2026, 11, 3, 8), now), '08:00 del 3 nov');
      expect(it.fmt.clockOn(DateTime(2026, 11, 8, 8), now), "08:00 dell'8 nov");
      expect(it.fmt.clockOn(DateTime(2026, 10, 1, 8), now), "08:00 dell'1 ott");
      expect(en.fmt.clockOn(DateTime(2026, 11, 22, 9, 5), now), '09:05');
      expect(en.fmt.clockOn(DateTime(2026, 11, 21, 23, 10), now), '23:10 yesterday');
      expect(en.fmt.clockOn(DateTime(2026, 11, 17, 8), now), '08:00 on Tuesday');
      expect(en.fmt.clockOn(DateTime(2026, 11, 3, 8), now), '08:00 on 3 Nov');
    });

    test('the night the clocks go forward, yesterday is still yesterday', () {
      // 23 hours between the two midnights where 29 March 2026 is that night
      expect(it.fmt.when(DateTime(2026, 3, 29, 10), DateTime(2026, 3, 30, 10)), 'ieri 10:00');
    });

    test('numbers and names', () {
      expect(it.fmt.number(1842), '1.842');
      expect(en.fmt.number(1234567), '1,234,567');
      expect(it.fmt.number(999), '999');
      expect(it.fmt.number(-1024), '−1.024');
      expect(it.fmt.names(['bob', 'carol', 'alice']), 'bob, carol e alice');
      expect(en.fmt.names(['bob', 'carol']), 'bob and carol');
      expect(it.fmt.names([]), '');
      expect(it.fmt.percentSpaced(.91), '91 %');
      expect(it.fmt.gen(41), '#41');
    });
  });

  test('percentage: whole, never 100 before the end', () {
    for (var i = 0; i <= 100; i++) {
      expect(it.fmt.percent(i / 100), '$i%');
      expect(it.fmt.percentSpaced(i / 100), '$i %');
    }
    expect(it.fmt.percent(.996), '99%');
    expect(it.fmt.percent(1 - 1e-13), '99%');
  });

  for (final s in [it, en]) {
    final isIt = s.lang == Lang.it;
    group(s.lang.name, () {
      String text(HubEvent e, [String? space = 'Survival']) =>
          s.events.text(e, space, s.fmt).map((p) => p.$1).join();

      test('every event type has a sentence and line', () {
        for (final type in EventType.all) {
          final e = _event(type, const {'n': 3, 'restoredFrom': 2, 'bytes': 1024, 'kind': 'push'});
          expect(text(e), isNot(type), reason: '$type without a sentence');
          expect(text(e), isNot(contains('null')), reason: type);
          expect(s.events.meta(e, 'Survival').first, 'Survival');
        }
        // unknown type: shown as it is, without errors
        expect(text(_event('future.type')), 'future.type');
      });

      test('the line names the server only in lists that mix servers', () {
        final push = _event(EventType.push, const {'kind': 'autosave'});
        expect(s.events.meta(push, 'Survival'), hasLength(2));
        expect(s.events.meta(push, 'Survival', showServer: false), hasLength(1));
        expect(s.events.meta(_event(EventType.unlock), 'Survival', showServer: false), isEmpty);
        // the size of what was saved, if the hub says it
        final sized = _event(EventType.push, const {
          'kind': 'autosave',
          'stats': {'size': 38 << 20},
        });
        expect(s.events.meta(sized, 'Survival'), [
          'Survival',
          isIt ? 'salvataggio automatico' : 'autosave',
          '38 MB',
        ]);
        // a deleted server keeps its id
        expect(s.events.meta(_event(EventType.unlock), null), ['survival']);
        expect(s.events.meta(_event(EventType.settings, const {}, null), null), ['Admin']);
        expect(s.events.meta(_event(EventType.disk, const {}, null), null), ['Hub']);
      });

      test('cleanup event: singular and plural', () {
        String gc(int n) => text(_event(EventType.gc, {'generations': n, 'bytes': 0}, null), null);
        expect(gc(1), contains(isIt ? '1 versione rimossa' : '1 version removed'));
        expect(gc(3), contains(isIt ? '3 versioni rimosse' : '3 versions removed'));
      });

      test('lock taken from an unresponsive holder: who held it, not «true»', () {
        String lock(Map<String, Object?> data) => text(_event(EventType.lock, data));
        final open = lock(const {'action': 'play'});
        expect(
          lock(const {'action': 'play', 'tookOver': 'carol'}),
          allOf(startsWith(open), contains('carol')),
        );
        final resumed = lock(const {'action': 'play', 'tookOver': 'alice'});
        expect(resumed, isNot(open));
        // a lock to upload is not a game
        expect(lock(const {'action': 'push'}), isNot(open));
        // resuming one's own session is not a takeover
        final own = _event(EventType.force, const {'from': 'alice', 'released': true});
        expect(text(own), isNot(text(_event(EventType.force, const {'from': 'bob'}))));
      });

      test('every hub error code has its own text', () {
        final seen = {for (final c in ErrorCode.values) s.errors.api(c, const {})};
        expect(seen, hasLength(ErrorCode.values.length));
        expect(seen, isNot(contains(isEmpty)));
        expect(seen, isNot(contains(contains('null'))));
        expect(
          s.errors.api(ErrorCode.locked, const {
            'lock': {'name': 'bob'},
          }),
          contains('bob'),
        );
      });

      test('port: a line for every state, a gentle notice for the expected refusals', () {
        for (final p in PortState.values) {
          expect(s.port.state(p), isNotEmpty);
          expect(s.port.detail(p, 25570), isNot(contains('null')));
        }
        expect(
          s.port.detail(
            PortState.reachable,
            25570,
            ago: s.fmt.ago(DateTime(2026), DateTime(2026, 1, 1, 0, 3)),
          ),
          allOf(contains('25570'), contains('3 min')),
        );
        final expected = {
          for (final c in ErrorCode.values)
            if (s.port.refused(c) != null) c,
        };
        expect(expected, {ErrorCode.rateLimited, ErrorCode.notLocked, ErrorCode.featureOff});
      });

      test('version titles say what the version is, in the language shown', () {
        final auto = AutoMessage.all.first;
        expect(s.versions.title(_gen(GenerationKind.push, message: 'new castle')), 'new castle');
        expect(
          s.versions.title(_gen(GenerationKind.push, message: auto)),
          s.sync.autoMessage(auto),
        );
        expect(s.versions.title(_gen(GenerationKind.autosave)), s.versions.autosave);
        // the hub writes this message in English, for its logs
        final whole = s.versions.title(
          _gen(GenerationKind.restore, message: 'restore of generation 3', from: 3),
        );
        final file = s.versions.title(
          _gen(
            GenerationKind.restore,
            message: 'restore of world/level.dat from generation 3',
            from: 3,
            path: 'world/level.dat',
          ),
        );
        expect(whole, isIt ? 'Ripristino della versione 3' : 'Restore of version 3');
        expect(file, isNot(whole));
        expect(file, isNot(contains('generation')));
      });

      test('history search: number, author, message as shown', () {
        final g = _gen(GenerationKind.autosave);
        for (final q in ['', '41', '#41', 'ALICE', s.versions.autosave]) {
          expect(s.versions.matches(g, q), isTrue, reason: q);
        }
        for (final q in ['4', '#4', 'bob']) {
          expect(s.versions.matches(g, q), isFalse, reason: q);
        }
      });

      test('restore: which versions stay', () {
        String body(int head) => s.versions
            .restoreBody(_gen(GenerationKind.push, n: 3), head: head, when: 'X')
            .map((p) => p.$1)
            .join();
        expect(body(4), allOf(contains('#5'), contains('#4')));
        expect(body(9), allOf(contains('#10'), contains('#4'), contains('#9')));
      });

      test('one word for an upload, never that of a save', () {
        final word = isIt ? 'caricando' : 'uploading';
        final other = RegExp(isIt ? 'salvand' : 'saving', caseSensitive: false);
        final texts = [
          text(_event(EventType.lock, const {'action': 'push'})),
          s.lock.uploadingTitle('bob'),
          s.lock.uploadingTitle(null),
          s.versions.restoreBlocked('bob', 'Survival', uploading: true),
        ];
        for (final t in texts) {
          expect(t, contains(word));
          expect(t, isNot(contains(other)));
        }
        expect(s.lock.uploading, isIt ? 'Caricamento' : 'Uploading');
      });

      test('no separators drawn with signs', () {
        final signs = RegExp('[·›»«→]');
        for (final t in [
          for (final p in PortState.values) s.port.detail(p, 25565, ago: 'X'),
          for (final app in [true, false]) s.link.offlineText(inApp: app, retryIn: 12),
          s.link.online('Homelab', 42),
          s.lock.playingText('X', 2, saved: 'Y'),
          s.cleanup.about,
        ]) {
          expect(t, isNot(contains(signs)));
        }
      });

      test('where nothing is known, nothing is made up', () {
        String rich(Rich r) => r.map((p) => p.$1).join();
        for (final t in [
          s.lock.staleText(null),
          rich(s.lock.staleLine('bob', null)),
          rich(s.takeover.forceStale('bob', null)),
          s.lock.freeLine(null, null),
          s.link.online(null, null),
          s.link.offlineText(inApp: true),
        ]) {
          expect(t, allOf(isNotEmpty, isNot(contains('null'))));
        }
      });

      test('players: none, one, many', () {
        String live(int n) => s.takeover.forceLive('bob', n).map((p) => p.$1).join();
        expect({live(0), live(1), live(3)}, hasLength(3));
        expect(live(0), isNot(contains('0')));
        expect(live(3), contains('3'));
        // an upload is not a game, and has no players
        String upload(int n) =>
            s.takeover.forceLive('bob', n, uploading: true).map((p) => p.$1).join();
        expect(upload(0), upload(3));
        expect(upload(0), isNot(contains(isIt ? 'giocando' : 'playing')));
        expect(s.join.count(2, 10), '2 / 10');
        expect(s.join.count(2, null), '2');
        expect(s.versions.damaged(1), isNot(s.versions.damaged(1, regions: true)));
        expect(s.versions.filesChanged(1), contains('1 file '));
      });

      test('cleanup: singular and plural', () {
        expect(
          s.cleanup.done(1, 'X'),
          contains(isIt ? '1 versione eliminata' : '1 version deleted'),
        );
        expect(
          s.cleanup.done(2, 'X'),
          contains(isIt ? '2 versioni eliminate' : '2 versions deleted'),
        );
        expect(
          s.cleanup.confirmBody('Survival', keep: 20, versions: 3, size: 'X'),
          allOf(contains('Survival'), contains('20'), contains('3')),
        );
      });
    });
  }

  test('one order for what a server runs: Minecraft, loader, mods', () {
    expect(
      it.world.facts(profile: Profile.minecraft, minecraft: '1.21.1', loader: 'neoforge', mods: 42),
      ['Minecraft 1.21.1', 'NeoForge', '42 mod'],
    );
    expect(it.world.facts(profile: Profile.minecraft), ['Minecraft']);
    expect(en.world.facts(profile: Profile.generic, mods: 3), ['Generic folder']);
    expect(en.world.loader('fabric', '0.16.9'), 'Fabric 0.16.9');
    expect(en.world.loader('something'), 'something');
  });

  test('versions to keep: the limits of the hub', () {
    expect(CleanupKeep.parse(' 20 '), 20);
    expect(CleanupKeep.parse('10000'), 10000);
    for (final t in ['', 'x', '0', '-1', '10001']) {
      expect(CleanupKeep.parse(t), isNull, reason: t);
    }
    expect(it.cleanup.keepInvalid, contains('10000'));
  });
}
