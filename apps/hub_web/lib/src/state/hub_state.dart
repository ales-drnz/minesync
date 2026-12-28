// Central state of the web UI: connection to the hub (with latency, live events
// and reconnection), who I am, servers, activity, language and theme saved in
// the browser. Pages read it and call its methods for shared data; the data of
// a single page (history, mods…) is requested by the page directly from
// [HubState.api].
import 'dart:async';
import 'dart:collection';

import 'package:flutter/widgets.dart';
import 'package:ms_l10n/ms_l10n.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../api/hub_api.dart';
import '../platform/web_platform.dart';

/// State of the connection to the hub.
enum HubConnection {
  /// First response not arrived yet.
  connecting,
  online,

  /// The hub does not respond: retries by itself.
  offline,

  /// The hub answers 401: this device is not in the ZeroTier network.
  denied,
}

/// Chosen theme: like the system, light or dark.
enum ThemeChoice { system, light, dark }

/// Dependencies, replaceable in tests.
final class HubDeps {
  HubDeps({
    required this.api,
    required this.platform,
    this.pollEvery = const Duration(seconds: 15),
    this.retryEvery = const Duration(seconds: 5),
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;

  final HubApi api;
  final WebPlatform platform;

  /// How often `GET /hub` is reread (latency, disk, role).
  final Duration pollEvery;

  /// Wait between one reconnection attempt and the next.
  final Duration retryEvery;

  /// Browser clock (fixed in tests).
  final DateTime Function() clock;
}

/// Keys in localStorage.
abstract final class PrefKeys {
  static const lang = 'minesync.lang';
  static const theme = 'minesync.theme';
}

/// Events kept in memory for the feed.
const _maxEvents = 500;

/// Events requested per page («Show older»).
const eventPageSize = 50;

/// The highest possible seq, to ask for the most recent events.
const _maxSeq = 9007199254740991;

final class HubState extends ChangeNotifier {
  HubState(this.deps) {
    _langPref = parseLang(deps.platform.readPref(PrefKeys.lang));
    _theme = switch (deps.platform.readPref(PrefKeys.theme)) {
      'light' => ThemeChoice.light,
      'dark' => ThemeChoice.dark,
      _ => ThemeChoice.system,
    };
  }

  final HubDeps deps;
  HubApi get api => deps.api;
  WebPlatform get platform => deps.platform;

  /// Set by a page that has to ask before it is left: false stays there. The
  /// router calls it (`onExit`).
  Future<bool> Function()? askBeforeLeaving;

  HubConnection _connection = HubConnection.connecting;
  HubConnection get connection => _connection;
  bool get online => _connection == HubConnection.online;

  /// How many times the hub was reached after it was not: what failed before is
  /// asked again when it grows ([RetryWhenOnline]).
  int get connections => _connections;
  int _connections = 0;

  HubInfo? _hub;
  HubInfo? get hub => _hub;
  Me? get me => _hub?.me;
  bool get isAdmin => _hub?.me.admin ?? false;

  int? _latencyMs;
  int? get latencyMs => _latencyMs;

  /// Last error (for messages and the access denied page).
  Object? _lastError;
  Object? get lastError => _lastError;

  /// Difference between the hub clock and the browser's.
  Duration _skew = Duration.zero;

  List<SpaceSummary> _spaces = const [];
  List<SpaceSummary> get spaces => _spaces;
  SpaceSummary? space(String id) => _spaces.where((s) => s.id == id).firstOrNull;

  /// Servers loaded at least once (to tell "empty" from "unknown").
  bool _spacesLoaded = false;
  bool get spacesLoaded => _spacesLoaded;

  final _events = SplayTreeMap<int, HubEvent>((a, b) => b.compareTo(a));

  /// Hub activity, newest first.
  List<HubEvent> get events => _events.values.toList();

  bool _eventsMore = false;

  /// There are older events to ask the hub for.
  bool get eventsMore => _eventsMore;

  bool _loadingOlder = false;
  bool get loadingOlder => _loadingOlder;

  Timer? _poll;
  Timer? _retry;
  DateTime? _retryAt;

  /// Seconds to the next try while offline, null while trying.
  int? get retryIn {
    if (_refreshing) return null;
    final left = _retryAt?.difference(deps.clock()) ?? deps.retryEvery;
    return (left.inMilliseconds / 1000).ceil().clamp(1, deps.retryEvery.inSeconds);
  }

  // world summary still being computed on the hub: the list is reread shortly,
  // at most 30 times in a row
  Timer? _worldPoll;
  var _worldTries = 0;
  Timer? _spacesDebounce;
  StreamSubscription<HubEvent>? _sse;
  bool _refreshing = false;
  bool _disposed = false;

  // --- clock ----------------------------------------------------------------

  /// Current time, corrected to the hub clock.
  DateTime now() => deps.clock().add(_skew);

  /// A hub instant (ms since epoch) in the browser's time zone.
  DateTime localTime(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

  // --- language and theme ---------------------------------------------------

  Lang? _langPref;

  /// Language chosen in this browser (null = automatic).
  Lang? get langPref => _langPref;

  /// Language in use: the saved choice, then the hub's («Admin › General») if it
  /// is not `auto`, then the browser's, then English.
  Lang get lang =>
      _langPref ??
      parseLang(_hub?.language == 'auto' ? null : _hub?.language) ??
      parseLang(platform.languages.join(',')) ??
      Lang.en;

  void setLang(Lang? l) {
    _langPref = l;
    platform.writePref(PrefKeys.lang, l?.name);
    _notify();
  }

  ThemeChoice _theme = ThemeChoice.system;
  ThemeChoice get themeChoice => _theme;

  void setTheme(ThemeChoice t) {
    _theme = t;
    platform.writePref(PrefKeys.theme, t == ThemeChoice.system ? null : t.name);
    _notify();
  }

  /// Effective brightness, given the system's.
  Brightness brightnessFor(Brightness system) => switch (_theme) {
    ThemeChoice.light => Brightness.light,
    ThemeChoice.dark => Brightness.dark,
    ThemeChoice.system => system,
  };

  MsThemeData themeFor(Brightness system) => MsThemeData(brightness: brightnessFor(system));

  // --- connection -----------------------------------------------------------

  /// First connection: hub, servers, activity, live events.
  Future<void> start() => _refreshHub();

  /// Retry right away («Retry»).
  Future<void> retry() {
    _retry?.cancel();
    return _refreshHub();
  }

  Future<void> _refreshHub() async {
    if (_refreshing || _disposed) return;
    _refreshing = true;
    final sw = Stopwatch()..start();
    try {
      final info = await api.hub();
      _latencyMs = sw.elapsedMilliseconds;
      final local = deps.clock();
      _skew = Duration(milliseconds: info.time - local.millisecondsSinceEpoch - _latencyMs! ~/ 2);
      // below one second it does not count: no durations jumping between one
      // poll and the next
      if (_skew.inSeconds.abs() < 2) _skew = Duration.zero;
      _hub = info;
      final wasOnline = online;
      if (!wasOnline) _connections++;
      _connection = HubConnection.online;
      _lastError = null;
      if (!wasOnline) {
        await Future.wait([refreshSpaces(), _loadRecentEvents()]);
        _listen();
      }
      _schedulePoll();
    } on ApiError catch (e) {
      if (e.code == ErrorCode.unauthenticated) {
        _setDenied(e);
      } else {
        _setOffline(e);
      }
    } on Object catch (e) {
      _setOffline(e);
    } finally {
      _refreshing = false;
    }
    _notify();
  }

  void _setDenied(Object e) {
    _connection = HubConnection.denied;
    _lastError = e;
    _hub = null;
    _stopLive();
  }

  void _setOffline(Object e) {
    _connection = HubConnection.offline;
    _lastError = e;
    _stopLive();
    _retry?.cancel();
    _retry = Timer(deps.retryEvery, _refreshHub);
    _retryAt = deps.clock().add(deps.retryEvery);
  }

  void _stopLive() {
    _sse?.cancel();
    _sse = null;
    _poll?.cancel();
    _poll = null;
  }

  void _schedulePoll() {
    _poll?.cancel();
    _poll = Timer(deps.pollEvery, _refreshHub);
  }

  /// Rereads the server list.
  Future<void> refreshSpaces() async {
    try {
      _spaces = await api.spaces();
      _spacesLoaded = true;
      _worldPoll?.cancel();
      if (_spaces.any((s) => s.worldPending) && _worldTries < 30 && !_disposed) {
        _worldTries++;
        _worldPoll = Timer(const Duration(seconds: 2), refreshSpaces);
      } else {
        _worldTries = 0;
      }
      _notify();
    } on HubOffline catch (e) {
      _setOffline(e);
      _notify();
    } on ApiError catch (e) {
      if (e.code == ErrorCode.unauthenticated) _setDenied(e);
      _notify();
    }
  }

  Future<void> _loadRecentEvents() async {
    try {
      final page = await api.events(before: _maxSeq, limit: eventPageSize);
      _eventsMore = page.more;
      for (final e in page.events) {
        _events[e.seq] = e;
      }
      _trimEvents();
    } on Object {
      // activity is not essential: it stays empty
    }
  }

  /// Asks the hub for the page of events before the oldest one in memory.
  /// Returns how many arrived.
  Future<int> loadOlderEvents() async {
    if (_loadingOlder || _events.isEmpty) return 0;
    _loadingOlder = true;
    _notify();
    try {
      final page = await api.events(before: _events.lastKey()!, limit: eventPageSize);
      _eventsMore = page.more;
      for (final e in page.events) {
        _events[e.seq] = e;
      }
      return page.events.length;
    } finally {
      _loadingOlder = false;
      _notify();
    }
  }

  void _listen() {
    if (_sse != null || _disposed) return;
    final after = _events.isEmpty ? null : _events.firstKey();
    _sse = api
        .eventStream(after: after)
        .listen(
          _onLiveEvent,
          onError: (Object _) {
            // the stream reconnects by itself; meanwhile the hub is checked
            if (online) unawaited(_refreshHub());
          },
        );
  }

  void _onLiveEvent(HubEvent e) {
    _events[e.seq] = e;
    _trimEvents();
    _scheduleSpacesRefresh();
    // role, hub name, disk: GET /hub is reread
    if (e.type == EventType.memberRole ||
        e.type == EventType.settings ||
        e.type == EventType.disk) {
      unawaited(_refreshHub());
    }
    _notify();
  }

  void _trimEvents() {
    while (_events.length > _maxEvents) {
      _events.remove(_events.lastKey());
      _eventsMore = true;
    }
  }

  void _scheduleSpacesRefresh() {
    _spacesDebounce?.cancel();
    _spacesDebounce = Timer(const Duration(milliseconds: 250), refreshSpaces);
  }

  // --- shared actions -------------------------------------------------------

  /// Creates a server (admin) and updates the list.
  Future<SpaceDetails> createSpace(String name, Profile profile) async {
    final d = await api.createSpace(name, profile);
    _spaces = [..._spaces.where((s) => s.id != d.summary.id), d.summary];
    _notify();
    unawaited(refreshSpaces());
    return d;
  }

  // --- service --------------------------------------------------------------

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Sets the state without network (tests and previews).
  @visibleForTesting
  void debugSet({
    HubConnection? connection,
    HubInfo? hub,
    int? latencyMs,
    List<SpaceSummary>? spaces,
    List<HubEvent>? events,
    bool? eventsMore,
    Object? lastError,
  }) {
    if (connection != null) {
      if (connection == HubConnection.online && !online) _connections++;
      _connection = connection;
    }
    if (hub != null) _hub = hub;
    if (latencyMs != null) _latencyMs = latencyMs;
    if (spaces != null) {
      _spaces = spaces;
      _spacesLoaded = true;
    }
    if (events != null) {
      _events
        ..clear()
        ..addEntries(events.map((e) => MapEntry(e.seq, e)));
    }
    if (eventsMore != null) _eventsMore = eventsMore;
    if (lastError != null) _lastError = lastError;
    _notify();
  }

  /// Stops the timers and the live stream without closing the state (tests).
  @visibleForTesting
  void debugStop() {
    _poll?.cancel();
    _retry?.cancel();
    _spacesDebounce?.cancel();
    _stopLive();
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    _retry?.cancel();
    _worldPoll?.cancel();
    _spacesDebounce?.cancel();
    _sse?.cancel();
    super.dispose();
  }
}

/// Provides the state to the widgets.
class HubStateScope extends InheritedNotifier<HubState> {
  const HubStateScope({super.key, required HubState state, required super.child})
    : super(notifier: state);

  /// The state, rebuilding the widget on every change.
  static HubState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HubStateScope>()!.notifier!;

  /// The state without dependency (callbacks, initState).
  static HubState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HubStateScope>()!.notifier!;
}
