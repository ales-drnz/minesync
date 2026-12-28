// Behaviour of the Telegram bot (B-TG-01…22) against a fake Telegram.
import 'dart:async';

import 'package:minesync_hub/src/telegram/messages.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:test/test.dart';

import 'telegram_support.dart';

const minute = Duration(minutes: 1);

void main() {
  group('opening and closing', () {
    late BotRig r;
    setUp(() => r = BotRig());
    tearDown(() => r.close());

    test('B-TG-01 a play lock announces the opening, the release the closing', () async {
      r.world.play('survival', 'alice');
      var t = await r.texts();
      expect(t, hasLength(1));
      expect(t[0], contains('<b>Survival</b> è aperto'));
      expect(t[0], contains('hosta <b>alice</b>'));
      expect(t[0], contains('zerotier.survival.mc.test'));
      expect(t[0], contains('192.0.2.10'));
      for (var i = 0; i < 13; i++) {
        r.world.emit(EventType.push, space: 'survival'); // saves every 5 minutes
        await r.after(const Duration(minutes: 5));
      }
      r.world.release('survival');
      t = await r.texts();
      expect(t, hasLength(2));
      expect(t[1], contains('<b>Survival</b> è chiuso'));
      expect(t[1], contains('sessione di 1h 5m'));
    });

    test('B-TG-02 an expired lock gives a single "not responding" close', () async {
      r.world.play('survival', 'alice');
      r.world.setStale('survival', true);
      await r.after(const Duration(seconds: 30));
      await r.after(const Duration(seconds: 30));
      await r.after(const Duration(minutes: 5));
      final t = await r.texts();
      expect(t, hasLength(2));
      expect(t[1], contains('è chiuso'));
      expect(t[1], contains('il client di alice non risponde più'));
    });

    test('B-TG-04 every line with an emoji, never the LAN, port only if not default', () async {
      r.world.play('survival', 'alice', port: 25565);
      r.world.play('creativo', 'bob', port: 25570);
      r.world.play('avventura', 'carol', ip: null);
      final t = await r.texts();
      for (final m in t) {
        expect(m, isNot(contains('198.51.100.77')));
        for (final l in m.split('\n')) {
          expect(l.runes.first, greaterThan(0x2000), reason: 'line without an emoji: $l');
        }
      }
      expect(t[0], contains('<code>192.0.2.10</code>'));
      expect(t[1], contains('<code>192.0.2.10:25570</code>'));
      expect(t[2].split('\n'), hasLength(3)); // no address line
    });

    test('B-TG-04 IPv6 with port in square brackets', () {
      expect(hostAddress('2001:db8::1', 25570), '[2001:db8::1]:25570');
      expect(hostAddress('2001:db8::1', null), '2001:db8::1');
    });

    test('B-TG-09 a push lock is never an open server', () async {
      r.world.play('survival', 'alice', action: 'push');
      await r.after(minute);
      r.world.release('survival');
      await r.after(minute);
      expect(await r.texts(), isEmpty);
      expect(r.bot.statusText(), contains('<b>Survival</b> — chiuso'));
    });

    test('B-TG-13 sessions of a deleted space are forgotten silently', () async {
      r.world.play('survival', 'alice');
      r.world.play('creativo', 'bob');
      await r.bot.idle();
      r.world.delete('survival'); // with the event
      r.world.delete('creativo', event: false); // found by the periodic watch
      await r.after(minute);
      await r.after(minute);
      expect(await r.texts(), hasLength(2)); // only the two openings
      expect(r.bot.tracked, isEmpty);
    });

    test('B-TG-14 a disk event becomes a warning with free space and threshold', () async {
      r.world.emit(
        EventType.disk,
        data: {'free': 512 << 20, 'total': 100 << 30, 'minFree': 1 << 30, 'level': 'warn'},
      );
      r.world.emit(
        EventType.disk,
        data: {'free': 100 << 20, 'total': 100 << 30, 'minFree': 1 << 30, 'level': 'full'},
      );
      final s = await r.sent();
      expect(s[0].text, contains('liberi 512 MB, soglia 1,0 GB'));
      expect(s[0].thread, isNull);
      expect(s[1].text, contains('pieno'));
    });
  });

  test('B-TG-03 on restart held locks are adopted silently, the close is announced', () async {
    final r = BotRig(before: [(w) => w.play('survival', 'alice', event: false)]);
    addTearDown(r.close);
    await r.after(minute);
    expect(await r.texts(), isEmpty);
    expect(r.bot.tracked, {'survival'});
    r.world.release('survival');
    final t = await r.texts();
    expect(t.single, contains('è chiuso'));
    expect(t.single, contains('sessione di 1m'));
  });

  test('B-TG-05 /status: open ones with host, players and DNS name, closed as closed', () async {
    final r = BotRig();
    addTearDown(r.close);
    r.world.play('survival', 'alice', players: ['bob', 'carol']);
    r.clock.advance(const Duration(minutes: 90));
    final s = r.bot.statusText();
    expect(s, contains('Stato dei server'));
    expect(s, contains('<b>Survival</b> — hosta alice da 1h 30m, in gioco: bob, carol'));
    expect(s, contains('zerotier.survival.mc.test'));
    expect(s, contains('<b>Creativo</b> — chiuso'));
    expect(s, contains('<b>Avventura</b> — chiuso'));
  });

  group('save watchdog', () {
    test('B-TG-06 one warning after 30 minutes without a push, the next push re-arms it', () async {
      final r = BotRig();
      addTearDown(r.close);
      r.world.play('survival', 'alice');
      await r.after(const Duration(minutes: 29));
      expect(await r.texts(), hasLength(1));
      await r.after(minute);
      var t = await r.texts();
      expect(t, hasLength(2));
      expect(t[1], contains('non salva sull\'hub da 30m'));
      await r.after(const Duration(minutes: 30));
      expect(await r.texts(), hasLength(2)); // only once
      r.world.emit(EventType.push, space: 'survival');
      await r.after(const Duration(minutes: 30));
      t = await r.texts();
      expect(t, hasLength(3));
    });

    test('B-TG-06 saves with nothing to upload (empty server): no warning', () async {
      final r = BotRig();
      addTearDown(r.close);
      r.world
        ..play('survival', 'alice')
        ..setSaves('survival', 0);
      // a save every 5 minutes, the world idle: no generation
      for (var i = 1; i <= 12; i++) {
        await r.after(const Duration(minutes: 5));
        r.world.setSaves('survival', i);
      }
      // the periodic watch (every 5 s) sees the last save
      await r.after(const Duration(seconds: 5));
      expect(await r.texts(), hasLength(1), reason: 'only «è aperto»');
      // saves really stop: the warning arrives
      await r.after(const Duration(minutes: 31));
      final t = await r.texts();
      expect(t, hasLength(2));
      expect(t[1], contains('non salva'));
    });

    test('B-TG-06 hourly saves: the warning waits for three missed saves', () async {
      final r = BotRig(autosaveMinutes: 60);
      addTearDown(r.close);
      r.world.play('survival', 'alice');
      await r.after(const Duration(minutes: 179));
      expect(await r.texts(), hasLength(1));
      await r.after(const Duration(minutes: 2));
      final t = await r.texts();
      expect(t, hasLength(2));
      expect(t[1], contains('non salva'));
    });

    test('opened only when the server is ready: the download does not count', () async {
      final r = BotRig();
      addTearDown(r.close);
      // «Play» pressed: lock taken, the host downloads updates for 40 minutes
      r.world.play('survival', 'alice', ready: false);
      await r.after(const Duration(minutes: 40));
      expect(await r.texts(), isEmpty, reason: 'neither open nor «not saving»');
      r.world.setReady('survival', true);
      var t = await r.texts();
      expect(t, hasLength(1));
      expect(t[0], contains('è aperto'));
      // the 30-minute count starts here
      await r.after(const Duration(minutes: 29));
      expect(await r.texts(), hasLength(1));
      // restart after a crash: the wait starts over
      r.world.setReady('survival', false);
      await r.after(const Duration(minutes: 10));
      r.world.setReady('survival', true);
      await r.after(const Duration(minutes: 29));
      expect(await r.texts(), hasLength(1));
      await r.after(const Duration(minutes: 2));
      t = await r.texts();
      expect(t, hasLength(2));
      expect(t[1], contains('non salva sull\'hub'));
    });

    test('a lock released before the server is ready gives no messages', () async {
      final r = BotRig();
      addTearDown(r.close);
      r.world.play('survival', 'alice', ready: false);
      await r.after(const Duration(minutes: 5));
      r.world.release('survival');
      await r.after(const Duration(minutes: 5));
      expect(await r.texts(), isEmpty);
    });

    test('B-TG-06 with warnings off nothing is sent and the session is not marked', () async {
      final r = BotRig(config: tgConfig(notify: const TelegramNotify(alerts: false)));
      addTearDown(r.close);
      r.world.play('survival', 'alice');
      await r.after(const Duration(minutes: 40));
      expect(await r.texts(), hasLength(1));
      r.bot.apply(tgConfig());
      await r.after(minute);
      final t = await r.texts();
      expect(t, hasLength(2));
      expect(t[1], contains('non salva'));
    });
  });

  test('B-TG-07 the bot is active only with enabled, token and chat', () async {
    for (final c in [tgConfig(enabled: false), tgConfig(token: null), tgConfig(chat: null)]) {
      final r = BotRig(config: c);
      r.world.play('survival', 'alice');
      expect(await r.texts(), isEmpty);
      expect(r.bot.status().state, c.enabled ? TelegramState.incomplete : TelegramState.disabled);
      await r.close();
    }
    final r = BotRig();
    addTearDown(r.close);
    expect(r.bot.status().state, TelegramState.active);
  });

  test('B-TG-08 durations: empty under a minute, 5m, 1h 30m, 3h 0m', () {
    expect(dur(const Duration(seconds: 59)), '');
    expect(dur(const Duration(minutes: 5)), '5m');
    expect(dur(const Duration(minutes: 90)), '1h 30m');
    expect(dur(const Duration(hours: 3)), '3h 0m');
  });

  group('sending', () {
    test('B-TG-10 on 429 waits retry_after instead of the backoff', () async {
      final r = BotRig();
      addTearDown(r.close);
      r.tg.plan.add(FakeTelegram.fail(429, 'Too Many Requests: retry after 7', retryAfter: 7));
      r.world.play('survival', 'alice');
      expect(await r.texts(), hasLength(1));
      expect(r.waits, [const Duration(seconds: 7)]);
      expect(r.bot.status().lastError, isNull);
    });

    test('B-TG-10 retry_after beyond the budget: a single attempt and the error stays', () async {
      final r = BotRig();
      addTearDown(r.close);
      r.tg.plan.add(FakeTelegram.fail(429, 'Too Many Requests: retry after 600', retryAfter: 600));
      r.world.play('survival', 'alice');
      expect(await r.texts(), isEmpty);
      expect(r.waits, isEmpty);
      expect(r.tg.calls.where((c) => c == 'sendMessage'), hasLength(1));
      final st = r.bot.status();
      expect(st.state, TelegramState.error);
      expect(st.lastError, contains('Too Many Requests'));
      expect(r.published.single.$1, EventType.telegramError);
    });

    test('B-TG-10 5xx errors: growing backoff, at most 3 attempts', () async {
      final r = BotRig();
      addTearDown(r.close);
      r.tg.plan
        ..add(FakeTelegram.fail(502, 'Bad Gateway'))
        ..add(FakeTelegram.fail(502, 'Bad Gateway'))
        ..add(FakeTelegram.fail(502, 'Bad Gateway'));
      r.world.play('survival', 'alice');
      expect(await r.texts(), isEmpty);
      expect(r.waits, [const Duration(seconds: 2), const Duration(seconds: 4)]);
    });
  });

  group('coalescing', () {
    late BotRig r;
    setUp(() => r = BotRig(config: tgConfig(coalesce: 1)));
    tearDown(() => r.close());

    test('B-TG-11 closed and reopened by the same host: silence, real duration', () async {
      r.world.play('survival', 'alice');
      await r.after(const Duration(minutes: 10));
      r.world.release('survival');
      await r.after(const Duration(seconds: 30));
      r.world.play('survival', 'alice');
      await r.after(minute);
      expect(await r.texts(), hasLength(1));
      await r.after(const Duration(minutes: 10));
      r.world.release('survival');
      await r.after(const Duration(seconds: 30));
      expect(await r.texts(), hasLength(1)); // still within the window
      await r.after(const Duration(seconds: 30));
      final t = await r.texts();
      expect(t, hasLength(2));
      expect(t[1], contains('sessione di 21m'));
    });

    test('B-TG-11 reopened by another: the close goes out at once, before the opening', () async {
      r.world.play('survival', 'alice');
      await r.after(const Duration(minutes: 5));
      r.world.release('survival');
      r.world.play('survival', 'bob');
      final t = await r.texts();
      expect(t, hasLength(3));
      expect(t[1], contains('è chiuso'));
      expect(t[2], contains('hosta <b>bob</b>'));
    });

    test('B-TG-12 expired, announced closed, then back alive: reopened and closed', () async {
      r.world.play('survival', 'alice');
      r.world.setStale('survival', true);
      await r.after(const Duration(seconds: 10));
      await r.after(minute);
      expect(await r.texts(), hasLength(2));
      r.world.setStale('survival', false); // heartbeat after a long pause
      await r.after(const Duration(seconds: 10));
      await r.after(const Duration(seconds: 10));
      var t = await r.texts();
      expect(t, hasLength(3));
      expect(t[2], contains('è aperto'));
      r.world.release('survival');
      await r.after(minute);
      t = await r.texts();
      expect(t, hasLength(4));
      expect(t[3], contains('è chiuso'));
    });

    test('B-TG-12 back alive within the window: no message, stays tracked', () async {
      r.world.play('survival', 'alice');
      r.world.setStale('survival', true);
      await r.after(const Duration(seconds: 10));
      r.world.setStale('survival', false);
      await r.after(const Duration(seconds: 10));
      await r.after(const Duration(minutes: 2));
      expect(await r.texts(), hasLength(1));
      expect(r.bot.tracked, {'survival'});
    });
  });

  group('reconfiguration', () {
    test(
      'B-TG-15 tracked while the bot is off; turned on for another chat, the close goes there',
      () async {
        final r = BotRig(config: tgConfig(enabled: false));
        addTearDown(r.close);
        r.world.play('survival', 'alice');
        await r.after(const Duration(minutes: 20));
        r.bot.apply(tgConfig(chat: tgChat2));
        r.world.release('survival');
        final s = await r.sent();
        expect(s.single.chat, tgChat2);
        expect(s.single.text, contains('sessione di 20m'));
      },
    );

    test('B-TG-15 the open and close flags remove the respective messages', () async {
      final r = BotRig(config: tgConfig(notify: const TelegramNotify(open: false)));
      addTearDown(r.close);
      r.world.play('survival', 'alice');
      r.world.release('survival');
      expect((await r.texts()).single, contains('chiuso'));
      r.bot.apply(tgConfig(notify: const TelegramNotify(close: false)));
      r.world.play('survival', 'alice');
      r.world.release('survival');
      final t = await r.texts();
      expect(t, hasLength(2));
      expect(t[1], contains('aperto'));
    });

    test('B-TG-17 messages queued before turning off are discarded', () async {
      final r = BotRig();
      addTearDown(r.close);
      r.tg.gate = Completer<void>();
      r.world.play('survival', 'alice'); // sending, held at the gate
      r.world.play('creativo', 'bob'); // queued
      r.world.play('avventura', 'carol'); // queued
      await Future<void>.delayed(Duration.zero);
      r.bot.apply(tgConfig(enabled: false));
      r.world.release('survival'); // with the bot off: nothing queued
      r.tg.gate!.complete();
      final s = await r.sent();
      expect(s.length, lessThanOrEqualTo(1));
      expect(s.where((m) => m.text.contains('Creativo') || m.text.contains('Avventura')), isEmpty);
      r.bot.apply(tgConfig());
      await r.bot.idle();
      expect(r.tg.sent.length, s.length);
    });

    test('B-TG-16 without /status no polling; on, it answers only in the right chat', () async {
      final r = BotRig(config: tgConfig(notify: const TelegramNotify(status: false)));
      addTearDown(r.close);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(r.tg.getUpdatesCalls, 0);
      expect(r.bot.polling, isFalse);

      r.bot.apply(tgConfig());
      expect(r.bot.polling, isTrue);
      await until(() => r.tg.calls.contains('getMe'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      r.tg.say('/status');
      r.tg.say('/status@msbot');
      r.tg.say('/status@altrobot');
      r.tg.say('/status', chat: tgChat2);
      r.tg.say('ciao');
      await until(() => r.tg.sent.length >= 2);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await r.bot.idle();
      expect(r.tg.sent, hasLength(2));
      expect(
        r.tg.sent.every((s) => s.chat == tgChat && s.text.contains('Stato dei server')),
        isTrue,
      );

      r.bot.apply(tgConfig(notify: const TelegramNotify(status: false)));
      expect(r.bot.polling, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final n = r.tg.getUpdatesCalls;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(r.tg.getUpdatesCalls, n);
    });
  });

  group('test message', () {
    test('B-TG-18 Telegram error verbatim with the time; a success clears it', () async {
      final r = BotRig();
      addTearDown(r.close);
      r.tg.plan.add(FakeTelegram.fail(400, 'Bad Request: chat not found'));
      await expectLater(
        r.bot.sendTest(token: tgToken, chat: tgChat),
        throwsA(isA<Object>().having((e) => '$e', 'testo', 'Bad Request: chat not found')),
      );
      var st = r.bot.status();
      expect(st.lastError, 'Bad Request: chat not found');
      expect(st.lastErrorAt, r.clock.wallMs());
      r.clock.advance(minute);
      final at = await r.bot.sendTest(token: tgToken, chat: tgChat);
      st = r.bot.status();
      expect(st.lastError, isNull);
      expect(st.lastSentAt, at);
      expect(st.lastSent, startsWith('✅ MineSync'));
    });

    test('B-TG-18 a network error never contains the token', () async {
      final r = BotRig();
      addTearDown(r.close);
      r.tg.networkDown = true;
      Object? err;
      try {
        await r.bot.sendTest(token: tgToken, chat: tgChat);
      } catch (e) {
        err = e;
      }
      expect('$err', isNot(contains(tgToken)));
      expect('$err', isNot(contains('AAAAAAAAAA')));
      expect(r.bot.status().lastError, isNot(contains(tgToken)));
      r.world.play('survival', 'alice');
      await r.bot.idle();
      expect(r.bot.status().lastError, isNot(contains(tgToken)));
      expect(r.published.toString(), isNot(contains(tgToken)));
    });
  });

  group('per-server topics', () {
    test('B-TG-19 space with a topic in its thread, the others in the main chat', () async {
      final r = BotRig(config: tgConfig(topics: {'survival': 42}));
      addTearDown(r.close);
      r.world.play('survival', 'alice');
      r.world.play('creativo', 'bob');
      final s = await r.sent();
      expect(s[0].thread, 42);
      expect(s[1].thread, isNull);
    });

    test('B-TG-19 a thread <= 1 is never sent', () async {
      final r = BotRig(config: tgConfig(topics: {'survival': 1}));
      addTearDown(r.close);
      r.world.play('survival', 'alice');
      expect((await r.sent()).single.thread, isNull);
    });

    test('B-TG-20 /status in a space\'s topic answers only for that one', () async {
      final r = BotRig(config: tgConfig(topics: {'survival': 42, 'creativo': 43}));
      addTearDown(r.close);
      await until(() => r.tg.calls.contains('getMe'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      r.tg.say('/status', thread: 42);
      await until(() => r.tg.sent.isNotEmpty);
      r.tg.say('/status');
      await until(() => r.tg.sent.length >= 2);
      r.tg.say('/status', thread: 99);
      await until(() => r.tg.sent.length >= 3);
      await r.bot.idle();
      final s = r.tg.sent;
      expect(s[0].thread, 42);
      expect(s[0].text, contains('Survival'));
      expect(s[0].text, isNot(contains('Creativo')));
      expect(s[1].thread, isNull);
      expect(s[1].text, allOf(contains('Survival'), contains('Creativo'), contains('Avventura')));
      expect(s[2].thread, 99);
      expect(s[2].text, allOf(contains('Survival'), contains('Creativo')));
    });

    test('B-TG-21 deleted topic: once in the main chat, the status names it', () async {
      final r = BotRig(config: tgConfig(topics: {'survival': 42}));
      addTearDown(r.close);
      r.tg.deletedThreads.add(42);
      r.world.play('survival', 'alice');
      final s = await r.sent();
      expect(s.single.thread, isNull);
      expect(s.single.text, contains('è aperto'));
      var st = r.bot.status();
      expect(st.missingTopics, ['survival']);
      expect(st.lastError, contains('Survival'));
      // the map changes: the missing topic disappears
      r.bot.apply(tgConfig(topics: {'survival': 50}));
      st = r.bot.status();
      expect(st.missingTopics, isEmpty);
    });

    test('B-TG-21 a test to a deleted topic: clear error, clean status', () async {
      final r = BotRig();
      addTearDown(r.close);
      r.tg.deletedThreads.add(42);
      Object? err;
      try {
        await r.bot.sendTest(token: tgToken, chat: tgChat, thread: 42, spaceName: 'Survival');
      } catch (e) {
        err = e;
      }
      expect('$err', contains('Survival'));
      expect(r.bot.status().lastError, isNull);
      expect(r.bot.status().missingTopics, isEmpty);
    });
  });

  test('B-TG-22 messages follow the configured language', () async {
    final r = BotRig(config: tgConfig(language: 'en'));
    addTearDown(r.close);
    r.world.play('survival', 'alice', players: ['bob']);
    r.world.release('survival');
    final t = await r.texts();
    expect(t[0], contains('is open'));
    expect(t[0], contains('hosted by'));
    expect(t[1], contains('is closed'));
    r.world.play('survival', 'alice');
    expect(r.bot.statusText(), contains('Server status'));
    expect(r.bot.statusText(), contains('<b>Creativo</b> — closed'));
    // `hub` follows the hub's language
    r.bot.apply(tgConfig(language: 'hub'));
    r.hubLang = 'en';
    expect(r.bot.statusText(), contains('Server status'));
    r.hubLang = 'it';
    expect(r.bot.statusText(), contains('Stato dei server'));
  });
}
