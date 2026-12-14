// The hub's Telegram bot: announces when a server opens and closes, warns if
// a live session stops saving or if the disk fills up, answers /status. It
// follows the hub events and, for clients that vanished without an unlock
// (crash, power loss), periodically looks at the lock snapshots.
//
// Sessions are tracked even while the bot is off: turning it back on does not
// lose the duration in the close message. The configuration changes on the
// fly with [apply].
import 'dart:async';
import 'dart:collection';
import 'dart:math' show max;

import 'package:ms_protocol/ms_protocol.dart';

import '../clock.dart';
import 'config.dart';
import 'messages.dart';
import 'transport.dart';

/// Publishes a hub event (the signature of `EventLog.publish` fits).
typedef PublishEvent = void Function(String type, {String? actor, Map<String, Object?> data});

enum _Kind { open, close, alert, status }

/// Open server that was announced (or adopted at restart).
final class _Session {
  _Session({
    required this.member,
    required this.host,
    required this.since,
    required this.start,
    required this.lastPush,
  });

  final String member;
  String host;

  /// The lock's `since`: identifies the lock session.
  int since;

  /// Start shown (stays the real one if it reopens right away).
  final int start;

  /// Last push seen (monotonic time), or last successful save with nothing
  /// to upload ([LockInfo.saves]).
  int lastPush;
  bool warned = false;

  /// Last [LockInfo.saves] seen.
  int? saves;
}

/// Close not yet announced (coalescing, B-TG-11).
final class _Pending {
  _Pending(this.s, this.notResponding, this.atWall, this.atMono);
  final _Session s;
  final String? notResponding;
  final int atWall;
  final int atMono;
}

/// Queued announcement, with the recipient fixed when it was queued.
final class _Out {
  _Out(this.token, this.chat, this.text, this.thread, this.space);
  final String token;
  final String chat;
  final String text;
  final int? thread;
  final String? space;
}

final class TelegramBot {
  TelegramBot({
    required TelegramTransport transport,
    required this.clock,
    required this.spaces,
    this.events,
    String? Function()? dnsZone,
    String Function()? hubLanguage,
    int? Function(String space)? autosaveMinutes,
    PublishEvent? publish,
    void Function(String)? log,
    Future<void> Function(Duration)? sleep,
    this.backoff = const Duration(seconds: 2),
    this.retryBudget = const Duration(seconds: 90),
    this.tickEvery = const Duration(seconds: 5),
    this.pollTimeoutSec = 10,
    this.pollRetry = const Duration(seconds: 10),
    this.pollIdle = const Duration(seconds: 1),
    this.maxQueue = 64,
    TelegramConfig config = const TelegramConfig(),
  }) : api = TelegramApi(transport),
       _dnsZone = dnsZone ?? (() => null),
       _hubLanguage = hubLanguage ?? (() => 'it'),
       _autosaveMinutes = autosaveMinutes ?? ((_) => null),
       _publish = publish,
       _log = log ?? ((_) {}),
       _sleep = sleep ?? Future<void>.delayed,
       _cfg = config;

  final TelegramApi api;
  final Clock clock;

  /// Spaces with the current lock (snapshots, never the mutex).
  final List<SpaceSummary> Function() spaces;
  final Stream<HubEvent>? events;
  final String? Function() _dnsZone;

  /// The hub's language (`it`/`en`) for `language: hub`.
  final String Function() _hubLanguage;

  /// Minutes between the space's autosaves (effective setting), for the
  /// threshold of the "not saving" warning.
  final int? Function(String space) _autosaveMinutes;
  final PublishEvent? _publish;
  final void Function(String) _log;
  final Future<void> Function(Duration) _sleep;

  /// Base wait between send attempts (if Telegram gives no retry_after).
  final Duration backoff;

  /// Maximum time spent waiting to retry a message.
  final Duration retryBudget;
  final Duration tickEvery;
  final int pollTimeoutSec;
  final Duration pollRetry;
  final Duration pollIdle;
  final int maxQueue;

  static const _tries = 3;

  TelegramConfig _cfg;
  final _open = <String, _Session>{};
  final _pending = <String, _Pending>{};
  final _out = ListQueue<_Out>();
  Future<void>? _drain;
  StreamSubscription<HubEvent>? _sub;
  Timer? _timer;
  bool _stopped = false;

  // state for GET /telegram
  int? _lastSentAt;
  String? _lastSent;
  String? _lastError;
  int? _lastErrorAt;
  bool _pollErr = false;
  int _lastErrorEvent = -1 << 62;
  String? _chatTitle;
  String? _botUsername;
  final _missing = <String>{};

  // /status poller
  int _pollGen = 0;
  String? _pollToken;
  final _recent = <TelegramChat>[];

  TelegramConfig get config => _cfg;

  /// Tracked sessions (tests and diagnostics).
  Set<String> get tracked => {..._open.keys, ..._pending.keys};

  /// The getUpdates poller is running.
  bool get polling => _pollToken != null;

  // ---------------------------------------------------------------- lifecycle

  /// Silently adopts the locks already held (hub restart, B-TG-03),
  /// subscribes to events and, with [timers], runs the periodic watch.
  void start({bool timers = true}) {
    final now = clock.monoMs();
    for (final sp in spaces()) {
      _names[sp.id] = sp.name;
      final lk = sp.lock;
      if (lk == null || lk.stale || lk.info.action != 'play') continue;
      _open[sp.id] = _Session(
        member: lk.memberId,
        host: lk.name,
        since: lk.since,
        start: lk.since,
        lastPush: now,
      );
    }
    _sub = events?.listen((e) {
      try {
        _onEvent(e);
      } catch (err, st) {
        _log('telegram: event ${e.type}: $err\n$st');
      }
    });
    if (timers) _timer = Timer.periodic(tickEvery, (_) => tick());
    _syncPoller();
    if (_cfg.active) unawaited(_refreshInfo());
  }

  Future<void> stop() async {
    _stopped = true;
    _timer?.cancel();
    await _sub?.cancel();
    _pollGen++;
    _pollToken = null;
    _out.clear();
    api.transport.close();
    try {
      await _drain?.timeout(const Duration(seconds: 2));
    } catch (_) {
      // send interrupted
    }
  }

  /// New configuration, valid immediately (B-TG-15/16/17).
  void apply(TelegramConfig c) {
    final old = _cfg;
    _cfg = c;
    final dest = old.token != c.token || old.chat != c.chat || old.active != c.active;
    if (dest) {
      _lastError = null;
      _lastErrorAt = null;
      _pollErr = false;
      _missing.clear();
      if (old.token != c.token || old.chat != c.chat) {
        _chatTitle = null;
        _botUsername = null;
      }
    } else {
      _missing.removeWhere((s) => old.topics[s] != c.topics[s]);
    }
    if (!c.active) _out.clear(); // no queue while the bot is off
    if (c.active && dest) {
      _log('telegram: bot active (chat ${c.chat})');
      unawaited(_refreshInfo());
    } else if (!c.active && old.active) {
      _log('telegram: bot disabled');
    }
    _syncPoller();
  }

  /// Waits until the announcement queue is empty.
  Future<void> idle() async {
    while (_drain != null) {
      await _drain;
    }
  }

  /// State for GET /telegram; [spaceIds] filters topics and missing topics.
  TelegramStatus status({Set<String>? spaceIds}) {
    final c = _cfg;
    final state = !c.enabled
        ? TelegramState.disabled
        : !c.active
        ? TelegramState.incomplete
        : _lastError != null
        ? TelegramState.error
        : TelegramState.active;
    return TelegramStatus(
      settings: c.view(spaces: spaceIds),
      state: state,
      chatTitle: _chatTitle,
      botUsername: _botUsername,
      lastSentAt: _lastSentAt,
      lastSent: _lastSent,
      lastError: _lastError,
      lastErrorAt: _lastErrorAt,
      missingTopics: [
        for (final s in _missing)
          if (spaceIds == null || spaceIds.contains(s)) s,
      ]..sort(),
    );
  }

  BotTexts _texts([String? lang]) {
    final l = lang ?? _cfg.language;
    return BotTexts.of(l == 'hub' ? _hubLanguage() : l);
  }

  // ---------------------------------------------------------------- events

  Map<String, SpaceSummary> _snapshot() => {for (final s in spaces()) s.id: s};

  void _onEvent(HubEvent e) {
    final id = e.space;
    switch (e.type) {
      case EventType.lock:
        final sp = _snapshot()[id];
        final lk = sp?.lock;
        if (sp != null && lk != null && !lk.stale) _opened(sp, lk);
      case EventType.unlock:
        if (id != null) _closed(id);
      case EventType.force:
        if (id == null) return;
        _closed(id);
        final sp = _snapshot()[id];
        final lk = sp?.lock;
        if (sp != null && lk != null && !lk.stale) _opened(sp, lk);
      case EventType.stale:
        final s = id == null ? null : _open[id];
        if (s != null) _closed(id!, notResponding: s.host);
      case EventType.push:
        final s = id == null ? null : _open[id];
        if (s != null) {
          s
            ..lastPush = clock.monoMs()
            ..warned = false;
        }
      case EventType.spaceDelete:
        // space deleted: the session is forgotten silently (B-TG-13)
        _open.remove(id);
        _pending.remove(id);
      case EventType.disk:
        final free = e.data['free'], min = e.data['minFree'];
        if (free is int && min is int) {
          _queue(
            _Kind.alert,
            null,
            _texts().disk(free: free, minFree: min, full: e.data['level'] == 'full'),
          );
        }
    }
  }

  /// Records a live play lock and, if needed, announces its opening.
  /// Idempotent per lock session: events and the periodic watch call it.
  void _opened(SpaceSummary sp, LockHolder lk) {
    if (lk.info.action != 'play') return; // manual push: never announced (B-TG-09)
    // opened only when the host says the server is ready: before that it
    // downloads updates (even half an hour on a slow connection) and nobody
    // can join yet; the periodic watch opens it on its next round
    if (!_ready(lk)) return;
    final id = sp.id;
    _names[id] = sp.name;
    final nowMono = clock.monoMs(), nowWall = clock.wallMs();
    final cur = _open[id];
    if (cur != null) {
      if (cur.since == lk.since && cur.member == lk.memberId) return;
      // the previous session ended without us noticing
      _open.remove(id);
      _flushClose(id, _Pending(cur, null, nowWall, nowMono));
    }
    final p = _pending.remove(id);
    if (p != null) {
      if (p.s.since == lk.since && p.s.member == lk.memberId) {
        // the same lock came back alive before the close went out (B-TG-12)
        _open[id] = p.s;
        return;
      }
      if (p.s.member == lk.memberId && nowMono - p.atMono <= _coalesceMs) {
        // closed and reopened right away by the same host: no message, the
        // session continues with its real duration (B-TG-11)
        _open[id] = p.s
          ..since = lk.since
          ..lastPush = nowMono
          ..warned = false;
        return;
      }
      _flushClose(id, p); // real close: before the new opening
    }
    _open[id] = _Session(
      member: lk.memberId,
      host: lk.name,
      since: lk.since,
      start: lk.since,
      lastPush: nowMono,
    );
    final zone = _dnsZone();
    _queue(
      _Kind.open,
      id,
      _texts().open(
        name: sp.name,
        host: lk.name,
        dnsName: zone == null ? null : 'zerotier.$id.$zone',
        address: lk.ip == null ? null : hostAddress(lk.ip!, lk.info.port),
      ),
    );
  }

  int get _coalesceMs => _cfg.coalesceMinutes * 60000;

  /// End of a session: the announcement goes out after the coalescing window.
  void _closed(String id, {String? notResponding}) {
    final s = _open.remove(id);
    if (s == null) return;
    final p = _Pending(s, notResponding, clock.wallMs(), clock.monoMs());
    if (_coalesceMs <= 0) {
      _flushClose(id, p);
    } else {
      _pending[id] = p;
    }
  }

  final _names = <String, String>{};

  void _flushClose(String id, _Pending p) {
    _queue(
      _Kind.close,
      id,
      _texts().close(
        name: _names[id] ?? id,
        session: Duration(milliseconds: p.atWall - p.s.start),
        notResponding: p.notResponding,
      ),
    );
  }

  /// Periodic watch: expired or revived locks, deleted spaces, the save
  /// watchdog, pending closes.
  void tick() {
    if (_stopped) return;
    try {
      final snap = _snapshot();
      for (final s in snap.values) {
        _names[s.id] = s.name;
      }
      _sweepLocks(snap);
      _watchdog(snap);
      _flushPending(snap);
    } catch (e, st) {
      _log('telegram: watch: $e\n$st');
    }
  }

  void _sweepLocks(Map<String, SpaceSummary> snap) {
    for (final e in _open.entries.toList()) {
      final sp = snap[e.key];
      if (sp == null) {
        _open.remove(e.key); // deleted: nothing to announce (B-TG-13)
        continue;
      }
      final lk = sp.lock, s = e.value;
      if (lk == null || lk.since != s.since || lk.memberId != s.member) {
        _closed(e.key);
      } else if (lk.stale) {
        _closed(e.key, notResponding: s.host); // B-TG-02
      } else {
        s.host = lk.name;
      }
    }
    for (final sp in snap.values) {
      final lk = sp.lock;
      if (lk != null && !lk.stale && !_open.containsKey(sp.id)) _opened(sp, lk);
    }
  }

  /// Server ready according to the host; a client that does not say so
  /// counts as ready.
  static bool _ready(LockHolder lk) => lk.info.ready ?? true;

  /// One warning per session if a live server has not saved for a long time
  /// (B-TG-06). Time counts only while the server is ready: while the host
  /// restarts the server (after a crash) the wait starts over.
  void _watchdog(Map<String, SpaceSummary> snap) {
    final now = clock.monoMs();
    for (final e in _open.entries) {
      final s = e.value;
      // with sparse saves (Admin > Sessions) the 30-minute warning would
      // fire in every session: at least three missed saves are required
      final every = _autosaveMinutes(e.key) ?? 0;
      final limit = max(_cfg.pushWarnMinutes, every * 3) * 60000;
      final sp = snap[e.key];
      final lk = sp?.lock;
      if (lk != null && !_ready(lk)) {
        s.lastPush = now;
        continue;
      }
      // a successful save even without a new generation (idle world, empty
      // paused server): the hub already has the state, no warning
      final saves = lk?.info.saves;
      if (saves != null && saves != s.saves) {
        final first = s.saves == null;
        s.saves = saves;
        // the first value seen (session adopted at restart) does not say when
        // the save happened: only a change counts
        if (!first) {
          s
            ..lastPush = now
            ..warned = false;
        }
      }
      if (s.warned || now - s.lastPush < limit) continue;
      if (sp == null || lk == null || lk.stale) continue;
      // with warnings off the session is not marked: once back on, it warns
      if (_queue(
        _Kind.alert,
        e.key,
        _texts().notSaving(
          name: sp.name,
          host: s.host,
          since: Duration(milliseconds: now - s.lastPush),
        ),
      )) {
        s.warned = true;
      }
    }
  }

  void _flushPending(Map<String, SpaceSummary> snap) {
    final now = clock.monoMs();
    for (final e in _pending.entries.toList()) {
      if (!snap.containsKey(e.key)) {
        _pending.remove(e.key);
        continue;
      }
      if (now - e.value.atMono >= _coalesceMs) {
        _pending.remove(e.key);
        _flushClose(e.key, e.value);
      }
    }
  }

  // ---------------------------------------------------------------- queue and sending

  bool _wants(_Kind k) => switch (k) {
    _Kind.open => _cfg.notify.open,
    _Kind.close => _cfg.notify.close,
    _Kind.alert => _cfg.notify.alerts,
    _Kind.status => _cfg.notify.status,
  };

  /// Queues without ever blocking the hub. With the bot off or that message
  /// type disabled it queues nothing (false). The message goes to the
  /// space's topic, if it has one ([thread] applies to /status).
  bool _queue(_Kind k, String? space, String text, {int? thread}) {
    final c = _cfg;
    if (_stopped || !c.active || !_wants(k)) return false;
    var th = thread;
    if (space != null && !_missing.contains(space)) th = c.topicOf(space);
    if (_out.length >= maxQueue) {
      _log('telegram: queue full, announcement dropped');
      return false;
    }
    _out.add(_Out(c.token!, c.chat!, text, th, space));
    _kick();
    return true;
  }

  void _kick() {
    if (_drain != null) return;
    _drain = _drainLoop().whenComplete(() {
      _drain = null;
      if (_out.isNotEmpty && !_stopped) _kick();
    });
  }

  Future<void> _drainLoop() async {
    while (_out.isNotEmpty && !_stopped) {
      final m = _out.removeFirst();
      // queued before a configuration change: must no longer be sent
      final c = _cfg;
      if (!c.active || c.token != m.token || c.chat != m.chat) continue;
      await _send(m);
    }
  }

  /// Sends, retrying transient errors: honours retry_after (429) and waits no
  /// more than [retryBudget] in total (B-TG-10).
  Future<void> _send(_Out m) async {
    TelegramError? err;
    var spent = Duration.zero;
    for (var attempt = 1; ; attempt++) {
      try {
        await api.sendMessage(m.token, m.chat, m.text, thread: m.thread);
        _recordSent(m.token, m.chat, m.text);
        return;
      } on TelegramError catch (e) {
        if (m.thread != null && e.threadNotFound) return _fallback(m);
        err = e;
        if (!e.retryable || attempt >= _tries || _stopped) break;
        final wait = e.retryAfter ?? backoff * attempt;
        if (spent + wait > retryBudget) break;
        await _sleep(wait);
        spent += wait;
      }
    }
    _recordErr(m.token, m.chat, err.message);
    _log('telegram: announcement not sent: ${err.message}');
  }

  /// The space's topic no longer exists: the announcement goes once to the
  /// main chat and the status names the topic until the map changes
  /// (B-TG-21).
  Future<void> _fallback(_Out m) async {
    final space = m.space!;
    _missing.add(space);
    try {
      await api.sendMessage(m.token, m.chat, m.text);
      _recordSent(m.token, m.chat, m.text);
      _recordErr(m.token, m.chat, _texts().topicMissing(_names[space] ?? space));
    } on TelegramError catch (e) {
      _recordErr(m.token, m.chat, e.message);
    }
  }

  void _recordSent(String token, String chat, String text) {
    if (token != _cfg.token || chat != _cfg.chat) return;
    _lastSentAt = clock.wallMs();
    _lastSent = firstLine(text);
    _lastError = null;
    _lastErrorAt = null;
    _pollErr = false;
  }

  /// [chat] null = poller error (applies to any chat).
  void _recordErr(String token, String? chat, String msg, {bool fromPoll = false}) {
    if (token != _cfg.token || (chat != null && chat != _cfg.chat)) return;
    _lastError = msg;
    _lastErrorAt = clock.wallMs();
    _pollErr = fromPoll;
    final now = clock.monoMs();
    if (now - _lastErrorEvent >= const Duration(hours: 1).inMilliseconds) {
      _lastErrorEvent = now;
      _publish?.call(EventType.telegramError, data: {'error': msg});
    }
  }

  Future<void> _refreshInfo() async {
    final c = _cfg;
    final token = c.token, chat = c.chat;
    if (token == null || chat == null) return;
    try {
      final u = await api.username(token);
      final t = await api.chatTitle(token, chat);
      if (_cfg.token == token && _cfg.chat == chat) {
        _botUsername = u;
        _chatTitle = t;
      }
    } on TelegramError {
      // it will show at the first send
    }
  }

  // ---------------------------------------------------------------- /status

  void _syncPoller() {
    final c = _cfg;
    final want = !_stopped && c.active && c.notify.status ? c.token : null;
    if (want == _pollToken) return;
    _pollGen++;
    _pollToken = want;
    _recent.clear();
    if (want != null) unawaited(_pollLoop(_pollGen, want));
  }

  Future<void> _pollLoop(int gen, String token) async {
    int? offset;
    while (gen == _pollGen && !_stopped) {
      List<Map<String, Object?>> ups;
      try {
        ups = await api.getUpdates(token, offset: offset, timeoutSec: pollTimeoutSec);
      } on TelegramError catch (e) {
        if (gen != _pollGen) return;
        _recordErr(token, null, e.message, fromPoll: true);
        await _sleep(pollRetry);
        continue;
      }
      if (gen != _pollGen) return;
      if (_pollErr && token == _cfg.token) {
        _lastError = null;
        _lastErrorAt = null;
        _pollErr = false;
      }
      for (final u in ups) {
        final uid = u['update_id'];
        if (uid is int && (offset == null || uid >= offset)) offset = uid + 1;
        final msg = u['message'];
        if (msg is Map<String, Object?>) {
          _remember(msg);
          _command(msg);
        }
      }
      if (ups.isEmpty) await _sleep(pollIdle);
    }
  }

  void _remember(Map<String, Object?> msg) {
    final c = _chatOf(msg);
    if (c == null) return;
    _recent.removeWhere((x) => x.id == c.id && x.thread == c.thread);
    _recent.insert(0, c);
    if (_recent.length > 50) _recent.removeLast();
  }

  static TelegramChat? _chatOf(Map<String, Object?> msg) {
    final chat = msg['chat'];
    if (chat is! Map<String, Object?> || chat['id'] is! int) return null;
    final th = msg['message_thread_id'];
    return TelegramChat(
      id: '${chat['id']}',
      type: chat['type'] is String ? chat['type']! as String : 'private',
      title: (chat['title'] ?? chat['username'] ?? chat['first_name']) as String?,
      thread: msg['is_topic_message'] == true && th is int && th > 1 ? th : null,
    );
  }

  /// Answers `/status` (also `/status@<bot>`) only in the configured chat,
  /// in the same topic; in a server's topic only for that server (B-TG-20).
  void _command(Map<String, Object?> msg) {
    final text = msg['text'];
    if (text is! String) return;
    final word = text.trim().split(RegExp(r'\s+')).first;
    final at = word.indexOf('@');
    final cmd = (at < 0 ? word : word.substring(0, at)).toLowerCase();
    if (cmd != '/status') return;
    if (at >= 0 &&
        _botUsername != null &&
        word.substring(at + 1).toLowerCase() != _botUsername!.toLowerCase()) {
      return; // command for another bot
    }
    final chat = msg['chat'];
    if (chat is! Map<String, Object?> || '${chat['id']}' != _cfg.chat) return;
    final th = msg['message_thread_id'];
    final thread = msg['is_topic_message'] == true && th is int && th > 1 ? th : null;
    Set<String>? only;
    if (thread != null) {
      only = {
        for (final e in _cfg.topics.entries)
          if (e.value == thread) e.key,
      };
    }
    _queue(_Kind.status, null, statusText(only: only), thread: thread);
  }

  /// Text of /status; [only] limits it to the given spaces (empty or none
  /// existing = all).
  String statusText({Set<String>? only}) {
    final now = clock.wallMs();
    final zone = _dnsZone();
    var list = spaces();
    if (only != null && only.isNotEmpty) {
      final sel = list.where((s) => only.contains(s.id)).toList();
      if (sel.isNotEmpty) list = sel;
    }
    return _texts().status([
      for (final sp in list)
        (
          sp.name,
          switch (sp.lock) {
            final lk? when !lk.stale && lk.info.action == 'play' => (
              name: sp.name,
              host: lk.name,
              since: Duration(milliseconds: now - lk.since),
              players: lk.info.players,
              dnsName: zone == null ? null : 'zerotier.${sp.id}.$zone',
              address: lk.ip == null ? null : hostAddress(lk.ip!, lk.info.port),
            ),
            _ => null,
          },
        ),
    ]);
  }

  // ---------------------------------------------------------------- test and find chat

  /// Test message with a configuration that may be unsaved, a single
  /// attempt. Returns the send time; throws [TelegramError] (already free of
  /// the token). A deleted topic gives a clear error without touching the
  /// state (B-TG-21); other errors are recorded (B-TG-18).
  Future<int> sendTest({
    required String token,
    required String chat,
    String? language,
    int? thread,
    String? spaceName,
  }) async {
    final t = _texts(language);
    final text = t.test(space: spaceName);
    try {
      await api.sendMessage(token, chat, text, thread: thread);
    } on TelegramError catch (e) {
      if (thread != null && e.threadNotFound) {
        throw TelegramError(t.topicMissing(spaceName ?? '$thread'), status: e.status);
      }
      _recordErr(token, chat, e.message);
      rethrow;
    }
    _recordSent(token, chat, text);
    return clock.wallMs();
  }

  /// Chats seen in the latest updates: the poller's buffer if it runs with
  /// this token, otherwise a getUpdates without confirming the offsets.
  Future<List<TelegramChat>> findChats(String token) async {
    if (_pollToken == token) return List.of(_recent);
    final ups = await api.getUpdates(token);
    final out = <TelegramChat>[];
    for (final u in ups.reversed) {
      final msg = u['message'];
      final c = msg is Map<String, Object?> ? _chatOf(msg) : null;
      if (c != null && !out.any((x) => x.id == c.id && x.thread == c.thread)) out.add(c);
    }
    return out;
  }
}
