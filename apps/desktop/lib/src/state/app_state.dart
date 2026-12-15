// Central app state: configuration, hub connection (with live events and
// reconnection), hub servers, activity, current screen, theme and language
// preferences. The screens read it and call its methods; no screen talks to
// the hub on its own.
import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_l10n/ms_l10n.dart';
import 'package:ms_minecraft/ms_minecraft.dart' show JavaRuntime;
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../platform/platform.dart';
import 'modpack_env.dart';
import 'modpack_state.dart';
import 'new_server_state.dart';
import 'space_state.dart';
import 'session_state.dart';

export 'modpack_env.dart';
export 'pack_browser.dart';
export 'modpack_state.dart';
export 'new_server_state.dart';
export 'session_state.dart';

/// State of the hub connection.
enum Connection { none, connecting, online, offline }

/// App screens.
sealed class AppRoute {
  const AppRoute();
}

final class FirstRunRoute extends AppRoute {
  const FirstRunRoute();
}

final class HomeRoute extends AppRoute {
  const HomeRoute();
}

final class ServerRoute extends AppRoute {
  const ServerRoute(this.space);
  final String space;
  @override
  bool operator ==(Object other) => other is ServerRoute && other.space == space;
  @override
  int get hashCode => space.hashCode;
}

final class SessionRoute extends AppRoute {
  const SessionRoute(this.space);
  final String space;
  @override
  bool operator ==(Object other) => other is SessionRoute && other.space == space;
  @override
  int get hashCode => space.hashCode;
}

final class HistoryRoute extends AppRoute {
  const HistoryRoute(this.space);
  final String space;
  @override
  bool operator ==(Object other) => other is HistoryRoute && other.space == space;
  @override
  int get hashCode => space.hashCode;
}

/// A server's Mod tab: [client] opens the players' pack.
final class ModpackRoute extends AppRoute {
  const ModpackRoute(this.space, {this.client = false});
  final String space;
  final bool client;
  @override
  bool operator ==(Object other) =>
      other is ModpackRoute && other.space == space && other.client == client;
  @override
  int get hashCode => Object.hash(space, client);
}

/// The «New server» flow (admin).
final class NewServerRoute extends AppRoute {
  const NewServerRoute();
}

final class SettingsRoute extends AppRoute {
  const SettingsRoute();
}

/// App dependencies, replaceable in tests.
final class AppDeps {
  AppDeps({
    required this.configDir,
    required this.platform,
    HubClient Function(Uri hub)? client,
    this.pollEvery = const Duration(seconds: 15),
    this.retryEvery = const Duration(seconds: 5),
    this.env = const {},
    this.session = const SessionEnv(),
    this.modpack,
  }) : makeClient = client ?? ((u) => HubClient(u, userAgent: 'minesync/0.1.7'));

  final String configDir;
  final PlatformServices platform;
  final HubClient Function(Uri hub) makeClient;

  /// How often latency is measured and the hub state is re-read.
  final Duration pollEvery;

  /// Wait between one reconnection attempt and the next.
  final Duration retryEvery;
  final Map<String, String> env;

  /// How the session servers are started (fake server in tests).
  final SessionEnv session;

  /// Modrinth, downloads and modpack tools (fake in tests); null = the real
  /// ones.
  final ModpackEnv? modpack;
}

final class AppState extends ChangeNotifier {
  AppState(this.deps) : config = AppConfig.load(deps.configDir) {
    deps.platform.updates.addListener(_onUpdateReady);
  }

  final AppDeps deps;
  final AppConfig config;

  HubClient? _client;
  HubClient? get client => _client;

  Connection _connection = Connection.none;
  Connection get connection => _connection;

  HubInfo? _hub;
  HubInfo? get hub => _hub;
  Me? get me => _hub?.me;

  int? _latencyMs;
  int? get latencyMs => _latencyMs;

  DateTime? _offlineSince;
  DateTime? get offlineSince => _offlineSince;

  /// Last connection error (for messages).
  Object? _lastError;
  Object? get lastError => _lastError;

  List<SpaceSummary> _spaces = const [];
  List<SpaceSummary> get spaces => _spaces;
  SpaceSummary? space(String id) => _spaces.where((s) => s.id == id).firstOrNull;

  final _events = ListQueue<HubEvent>();

  /// Older events loaded on request («All activity»), newest first; all
  /// older than the ones in [_events].
  final _older = <HubEvent>[];
  bool _olderEnd = false;
  bool _olderLoading = false;
  Object? _olderError;

  /// Hub activity, newest first: the recent one and the older pages loaded
  /// with [loadOlderEvents].
  List<HubEvent> get events => [..._events.toList().reversed, ..._older];
  int _lastSeq = 0;

  /// There are no older events on the hub.
  bool get olderEventsEnd => _olderEnd;
  bool get olderEventsLoading => _olderLoading;
  Object? get olderEventsError => _olderError;

  /// Loads the page of events before the oldest one already known
  /// (`GET /events?before=`): the hub also reads them from disk.
  Future<void> loadOlderEvents({int page = 50}) async {
    final c = _client;
    if (c == null || _olderLoading || _olderEnd) return;
    final known = events;
    final before = known.isEmpty ? _maxSeq : known.last.seq;
    if (before <= 1) {
      _olderEnd = true;
      _notify();
      return;
    }
    _olderLoading = true;
    _olderError = null;
    _notify();
    try {
      final p = await c.eventsBefore(before, limit: page);
      for (final e in p.events) {
        if (e.seq < before) _older.add(e);
      }
      _olderEnd = !p.more;
    } on Object catch (e) {
      _olderError = e;
    } finally {
      _olderLoading = false;
      _notify();
    }
  }

  /// "Before everything": a seq larger than any event.
  static const _maxSeq = 9007199254740991;

  AppRoute _route = const HomeRoute();
  AppRoute get route => _route;

  Timer? _poll;
  Timer? _retry;

  // world summary still being computed on the hub (after a save or a
  // restore): the list is re-read shortly, at most [_worldTries] times
  Timer? _worldPoll;
  var _worldTries = 0;
  static const _worldTriesMax = 30;
  StreamSubscription<HubEvent>? _sse;
  bool _disposed = false;

  // --- preferences -----------------------------------------------------------

  MsThemeData get theme => MsThemeData(
    palette: config.prefs['palette'] == 'abisso' ? MsPalette.abisso : MsPalette.prato,
    brightness: switch (config.prefs['theme']) {
      'light' => Brightness.light,
      'system' => WidgetsBinding.instance.platformDispatcher.platformBrightness,
      _ => Brightness.dark,
    },
    reducedMotion: config.prefs['reducedMotion'] == true,
    sizeStep: (config.prefs['sizeStep'] as int?) ?? 0,
  );

  Lang get lang => parseLang(config.lang) ?? langFromEnv(deps.env, fallback: Lang.it);

  Future<void> setTheme(MsThemeData t) async {
    config.prefs
      ..['palette'] = t.palette.name
      ..['theme'] = t.brightness == Brightness.light ? 'light' : 'dark'
      ..['reducedMotion'] = t.reducedMotion
      ..['sizeStep'] = t.sizeStep;
    await _save();
  }

  /// App language; null = same as the system.
  Future<void> setLang(Lang? l) async {
    config.lang = l?.name;
    await _save();
  }

  // --- update dialog ---------------------------------------------

  int _updatePromptSeq = 0;
  bool _updatePromptExplicit = false;

  /// Requests to show the update dialog: one at startup, after the first
  /// check, and one for every «Check now» in the settings.
  int get updatePromptSeq => _updatePromptSeq;

  /// The last request comes from «Check now»: the dialog is shown even
  /// for a postponed version.
  bool get updatePromptExplicit => _updatePromptExplicit;

  void requestUpdatePrompt({required bool explicit}) {
    _updatePromptSeq++;
    _updatePromptExplicit = explicit;
    _notify();
  }

  /// Version for which «Later» was chosen: at startup the dialog does
  /// not come back until an even newer version is out.
  String? get updateLater => config.prefs['updateLater'] as String?;

  /// The dialog for [version]: always when asked for by hand, at startup
  /// only for a version that was not postponed.
  bool shouldPromptUpdate(String version, {required bool explicit}) =>
      explicit || updateLater != version;

  /// Sets any local preference and saves it.
  Future<void> setPref(String key, Object? value) async {
    if (value == null) {
      config.prefs.remove(key);
    } else {
      config.prefs[key] = value;
    }
    // the interface changes at once (e.g. «Notification on»), the file is
    // written afterwards
    _notify();
    await _save();
  }

  /// Preference [name] of server [space] on this PC (`java`, `xmx`,
  /// `autostop`), which also applies at once to the running session.
  Future<void> setServerPref(String space, String name, Object? value) async {
    final key = ServerPrefs.key(space, name);
    if (value == null) {
      config.prefs.remove(key);
    } else {
      config.prefs[key] = value;
    }
    final s = session;
    if (s != null && s.space == space) s.updatePrefs(ServerPrefs.fromPrefs(config.prefs, space));
    // the interface changes at once, the file is written afterwards
    _notify();
    await _save();
  }

  Future<void> _save() async {
    await config.save(deps.configDir);
    _notify();
  }

  // --- navigation ------------------------------------------------------------

  void go(AppRoute r) {
    if (_route == r) return;
    _route = r;
    _notify();
  }

  // --- startup and connection ------------------------------------------------

  /// Starts: with no hub configured it goes to first run, otherwise it
  /// connects.
  Future<void> start() async {
    if (config.hub == null) {
      _route = const FirstRunRoute();
      _notify();
      return;
    }
    await _connect(Uri.parse(config.hub!));
  }

  /// Connects the app to a new hub (first run or "change hub"). Throws if
  /// the hub does not respond or does not recognise the user: nothing is
  /// saved.
  Future<HubInfo> connectTo(String address) async {
    var a = address.trim();
    if (!a.contains('://')) a = 'http://$a';
    var uri = Uri.parse(a);
    if (!uri.hasPort) uri = uri.replace(port: 8084);
    final c = deps.makeClient(uri);
    try {
      final info = await c.hub();
      _replaceClient(c);
      config.hub = uri.toString();
      await config.save(deps.configDir);
      _hub = info;
      _setOnline();
      await refreshSpaces();
      _listen();
      _schedulePoll();
      _route = const HomeRoute();
      _notify();
      return info;
    } catch (_) {
      c.close(force: true);
      rethrow;
    }
  }

  Future<void> _connect(Uri uri) async {
    _replaceClient(deps.makeClient(uri));
    _connection = Connection.connecting;
    _notify();
    await _refreshHub();
  }

  void _replaceClient(HubClient c) {
    _sse?.cancel();
    _sse = null;
    _client?.close(force: true);
    _client = c;
  }

  /// Retry right away («Try again» button).
  Future<void> retry() async {
    _retry?.cancel();
    await _refreshHub();
  }

  Future<void> _refreshHub() async {
    final c = _client;
    if (c == null) return;
    final sw = Stopwatch()..start();
    try {
      _hub = await c.hub();
      _latencyMs = sw.elapsedMilliseconds;
      final wasOnline = _connection == Connection.online;
      _setOnline();
      if (!wasOnline) {
        await refreshSpaces();
        _listen();
      }
      _schedulePoll();
    } on Object catch (e) {
      _setOffline(e);
    }
    _notify();
  }

  void _setOnline() {
    _connection = Connection.online;
    _offlineSince = null;
    _lastError = null;
  }

  void _setOffline(Object e) {
    if (_connection != Connection.offline) _offlineSince = DateTime.now();
    _connection = Connection.offline;
    _lastError = e;
    _sse?.cancel();
    _sse = null;
    _poll?.cancel();
    _retry?.cancel();
    _retry = Timer(deps.retryEvery, _refreshHub);
  }

  void _schedulePoll() {
    _poll?.cancel();
    _poll = Timer(deps.pollEvery, _refreshHub);
  }

  /// Re-reads the server list.
  Future<void> refreshSpaces() async {
    final c = _client;
    if (c == null) return;
    try {
      _spaces = await c.spaces();
      _afterSpacesRefresh();
      if (_events.isEmpty) {
        // the most recent ones; the others are browsed with loadOlderEvents
        final p = await c.eventsBefore(_maxSeq, limit: 100);
        p.events.reversed.forEach(_addEvent);
        _olderEnd = !p.more;
      }
      _notify();
    } on Object catch (e) {
      _setOffline(e);
      _notify();
    }
  }

  void _listen() {
    final c = _client;
    if (c == null || _sse != null) return;
    _sse = c
        .eventStream(after: _lastSeq == 0 ? null : _lastSeq)
        .listen(
          (e) {
            _addEvent(e);
            _onLiveEvent(e);
            _scheduleSpacesRefresh();
            _notify();
          },
          onError: (Object e) {
            _sse = null;
            _setOffline(e);
            _notify();
          },
          onDone: () {
            // the stream closed (hub restarted, network): reconnect
            _sse = null;
            if (!_disposed && _connection == Connection.online) _listen();
          },
        );
  }

  Timer? _spacesDebounce;
  void _scheduleSpacesRefresh() {
    _spacesDebounce?.cancel();
    _spacesDebounce = Timer(const Duration(milliseconds: 200), refreshSpaces);
  }

  void _addEvent(HubEvent e) {
    if (e.seq <= _lastSeq && _lastSeq != 0) return;
    _lastSeq = e.seq;
    _events.add(e);
    while (_events.length > 200) {
      final out = _events.removeFirst();
      // with older pages already loaded, no gaps are left in the middle
      if (_older.isNotEmpty) {
        _older.insert(0, out);
      } else {
        _olderEnd = false;
      }
    }
  }

  // --- local links ------------------------------------------------------

  /// Local folder of a server, or null if it is not linked.
  String? folderOf(String space) => config.links[space];

  Future<void> link(String space, String folder) async {
    config.links[space] = folder;
    await _save();
  }

  Future<void> unlink(String space) async {
    config.links.remove(space);
    await _save();
  }

  // === servers on this PC, first run, admin actions ==========================
  // Section for the Home, Server, History and First run screens: local state
  // of the servers, background prefetch, "notify me when it frees up".

  /// PC readings (replaceable in tests).
  LocalProbe localProbe = const LocalProbe();

  /// Clock and time zone of the screens (fixed in tests and previews).
  DateTime Function() now = DateTime.now;
  DateTime Function(int ms) localTime = DateTime.fromMillisecondsSinceEpoch;

  final _spaceStates = <String, SpaceState>{};

  /// Local state of server [id] (created on first request).
  SpaceState spaceState(String id) => _spaceStates.putIfAbsent(id, () => SpaceState(this, id));

  /// Modrinth, downloads and modpack tools.
  late final ModpackEnv modpackEnv = deps.modpack ?? ModpackEnv.io(deps.configDir, env: deps.env);

  final _modpacks = <String, ModpackController>{};

  /// Modpack of server [id] on this PC.
  ModpackController modpack(String id) =>
      _modpacks.putIfAbsent(id, () => ModpackController(this, id));

  NewServerController? _newServer;

  /// The «New server» flow in progress (stays alive when the screen
  /// changes).
  NewServerController get newServer => _newServer ??= NewServerController(this);

  /// Closes the flow: the next one starts from scratch.
  void resetNewServer() {
    _newServer?.dispose();
    _newServer = null;
  }

  String get _home =>
      deps.env['HOME'] ??
      deps.env['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      Platform.environment['USERPROFILE'] ??
      '.';

  /// Folder where the worlds live (chosen at first run).
  String get worldsDir =>
      config.prefs['worldsDir'] as String? ?? '$_home${Platform.pathSeparator}MineSync';

  /// Proposed folder for server [id].
  String defaultFolderFor(String id) => '$worldsDir${Platform.pathSeparator}$id';

  /// [path] with the user folder abbreviated to `~`.
  /// The opposite of [displayPath]: a leading `~` becomes the home folder
  /// again (Dart does not expand it: a folder named «~» would be created).
  String expandPath(String path) {
    final p = path.trim();
    if (p == '~') return _home;
    if (p.startsWith('~/') || p.startsWith('~\\')) return '$_home${p.substring(1)}';
    return p;
  }

  /// Changes the worlds folder; empty goes back to the default. It applies
  /// to new servers: linked ones stay where they are.
  Future<void> setWorldsDir(String text) async {
    final p = expandPath(text);
    await setPref('worldsDir', p.isEmpty ? null : p);
    _worldsDisk = null;
  }

  String displayPath(String path) {
    final h = _home;
    return h.length > 1 && path.startsWith(h) ? '~${path.substring(h.length)}' : path;
  }

  List<JavaRuntime>? _javas;
  DiskSpace? _worldsDisk;
  bool _pcProbed = false;

  /// Java runtimes found on the PC (null until the search is done).
  List<JavaRuntime>? get javas => _javas;

  /// Space of the worlds disk.
  DiskSpace? get worldsDisk => _worldsDisk;

  /// Reads Java and free space of the PC, once (or again with [force]).
  Future<void> probePc({bool force = false}) async {
    if (_pcProbed && !force) return;
    _pcProbed = true;
    try {
      _worldsDisk = await localProbe.disk(worldsDir);
      _notify();
      _javas = await localProbe.java();
    } on Object {
      _javas ??= const [];
    }
    _notify();
  }

  /// Tries [address] without saving anything: who I am for the hub and which
  /// servers there are. Throws like [connectTo].
  Future<(HubInfo, List<SpaceSummary>)> probeHub(String address) async {
    final o = debugProbeHub;
    if (o != null) return o(address);
    final c = deps.makeClient(hubUri(address));
    try {
      final info = await c.hub();
      final spaces = await c.spaces();
      return (info, spaces);
    } finally {
      c.close(force: true);
    }
  }

  /// Replaces [probeHub] in screen tests (no network).
  @visibleForTesting
  Future<(HubInfo, List<SpaceSummary>)> Function(String address)? debugProbeHub;

  /// Normalised hub address (default scheme and port).
  static Uri hubUri(String address) {
    var a = address.trim();
    if (!a.contains('://')) a = 'http://$a';
    var uri = Uri.parse(a);
    if (!uri.hasPort) uri = uri.replace(port: 8084);
    return uri;
  }

  /// Creates a server (admin only).
  Future<SpaceSummary> createSpace(String name, Profile profile) async {
    final s = await _client!.createSpace(name, profile);
    await refreshSpaces();
    return s;
  }

  /// Frees server [id] by taking the lock from its holder: anyone if it is
  /// stale, only an admin if it is alive. The server stays free for whoever
  /// presses «Play».
  Future<void> forceUnlock(String id, {LockHolder? expect}) async {
    try {
      await _client!.forceReleaseLock(id, expect: expect);
    } finally {
      await refreshSpaces();
    }
  }

  /// Brings server [id] back to version [n] by creating a new version
  /// (admin only).
  Future<GenerationSummary> restore(String id, int n) async {
    final g = await _client!.restore(id, n);
    await refreshSpaces();
    _spaceStates[id]?.invalidateHistory();
    return g;
  }

  // --- hub settings per server, port check, cleanup ----------

  final _details = <String, SpaceDetails>{};
  final _detailsLoading = <String>{};

  /// Detail of server [id] read from the hub (effective session settings and
  /// protections), if already loaded with [loadDetails].
  SpaceDetails? details(String id) => _details[id];

  /// Session settings the hub wants for [id] (the factory defaults until
  /// they are known).
  SessionSettings sessionSettings(String id) =>
      _details[id]?.settings?.sessions ?? const SessionSettings();

  /// Reads the detail of [id] from the hub (once; [force] to re-read).
  Future<void> loadDetails(String id, {bool force = false}) async {
    final c = _client;
    if (c == null || _detailsLoading.contains(id) || (_details.containsKey(id) && !force)) return;
    _detailsLoading.add(id);
    try {
      _details[id] = await c.space(id);
      _notify();
    } on Object {
      // it is retried on the next request
    } finally {
      _detailsLoading.remove(id);
    }
  }

  /// The client, or [HubUnreachable] if the app is not connected to a hub.
  HubClient get _need => _client ?? (throw const HubUnreachable('not connected'));

  /// Repeats the port check of the host of [id]. Throws [ApiError] with
  /// `not_locked`, `feature_off` or `rate_limited` (10 s are needed between
  /// two checks); the result then arrives with the `port` event.
  Future<PortCheck> retryPortCheck(String id) async {
    final r = await _need.portCheck(id);
    unawaited(refreshSpaces());
    return r;
  }

  /// Preview of the hub's manual cleanup (admin): keeps the last [keep]
  /// versions of each server.
  Future<GcPreview> gcPreview(int keep) => _need.gcPreview(keep: keep);

  /// Manual cleanup now (admin); then the hub's space is re-read.
  Future<GcReport> runGc(int keep) async {
    final r = await _need.gc(keep: keep);
    unawaited(_refreshHub());
    return r;
  }

  /// Desktop notification when server [id] frees up.
  bool notifyWhenFree(String id) => config.prefs['notifyFree.$id'] == true;

  Future<void> setNotifyWhenFree(String id, bool on) => setPref('notifyFree.$id', on ? true : null);

  bool _updateDismissed = false;

  /// The "update ready" notice was postponed.
  bool get updateDismissed => _updateDismissed;

  void dismissUpdate() {
    _updateDismissed = true;
    _notify();
  }

  void _onLiveEvent(HubEvent e) {
    // settings changed by the Admin: the already known details are re-read
    if (e.type == EventType.settings) {
      for (final k in _details.keys.toList()) {
        unawaited(loadDetails(k, force: true));
      }
    }
    final id = e.space;
    if (id == null) return;
    if (e.type == EventType.spaceUpdate && _details.containsKey(id)) {
      unawaited(loadDetails(id, force: true));
    }
    final name = space(id)?.name ?? id;
    final t = AppStrings(lang).session;
    final ns = deps.platform.notifications;
    // the awaited server freed up (notice requested for that server)
    if ((e.type == EventType.unlock || e.type == EventType.force) && notifyWhenFree(id)) {
      if (shouldNotify('serverFree')) unawaited(ns.show(title: name, body: t.notifyFree));
      unawaited(setNotifyWhenFree(id, false));
    }
    // a friend started a server (not when this PC starts it: an already
    // finished session, still on screen, does not count)
    if (e.type == EventType.lock &&
        (e.data['action'] ?? 'play') == 'play' &&
        shouldNotify('friendOpens') &&
        e.actor != null &&
        e.actor != me?.name &&
        !(hosting && session?.space == id)) {
      unawaited(ns.show(title: name, body: t.notifyOpened(e.actor!)));
    }
    if (e.type == 'space.delete') {
      _spaceStates.remove(id)?.dispose();
      _modpacks.remove(id)?.dispose();
    }
  }

  /// Prefetch: the server being downloaded in the background, or null.
  String? get prefetching {
    for (final s in _spaceStates.values) {
      if (s.transfer?.background ?? false) return s.id;
    }
    return null;
  }

  /// Heads already tried by the prefetch (to avoid retrying in a loop).
  final _prefetchTried = <String, int>{};
  bool _prefetchRunning = false;

  /// After every re-read of the servers: prefetches the news of the linked
  /// servers, one at a time, if none of them is in use on this PC.
  void _afterSpacesRefresh() {
    _worldPoll?.cancel();
    if (_spaces.any((s) => s.worldPending) && _worldTries < _worldTriesMax && !_disposed) {
      _worldTries++;
      _worldPoll = Timer(const Duration(seconds: 2), () => unawaited(refreshSpaces()));
    } else {
      _worldTries = 0;
    }
    for (final s in _spaceStates.values) {
      if (s.loaded && !s.busy) unawaited(s.refresh());
    }
    if (config.prefs['prefetch'] == false || _prefetchRunning) return;
    unawaited(_prefetch());
  }

  Future<void> _prefetch() async {
    _prefetchRunning = true;
    try {
      for (final sp in List.of(_spaces)) {
        if (_disposed || _connection != Connection.online) return;
        final head = sp.head;
        if (head == null || folderOf(sp.id) == null) continue;
        if (sp.lock?.memberId == me?.id && sp.lock != null) continue;
        if (_prefetchTried[sp.id] == head.n) continue;
        final ss = spaceState(sp.id);
        if (ss.busy) continue;
        if (_folderInUse(sp.id)) continue;
        if (!ss.loaded) await ss.refresh();
        if (ss.baseN == head.n) continue;
        // again after the wait, with nothing awaited before the pull: a
        // session started meanwhile owns the folder
        if (_folderInUse(sp.id) || ss.busy) continue;
        _prefetchTried[sp.id] = head.n;
        await ss.pull(background: true);
      }
    } finally {
      _prefetchRunning = false;
    }
  }

  /// True while the session of this PC works on the folder of [space]: from
  /// the sync before the lock (when the hub does not show it as ours yet)
  /// to the final upload, and while a conflict waits for a choice; or while
  /// the modpack's Apply changes it. The prefetch stays off it: two engines
  /// on one folder pull and push over each other.
  bool _folderInUse(String space) {
    final s = _session;
    if (s != null && s.space == space && (s.active || s.phase == SessionPhase.conflict)) {
      return true;
    }
    return _modpacks[space]?.applying ?? false;
  }

  // --- game session (see session_state.dart) ------------------------------

  SessionController? _session;
  StreamSubscription<SessionSignal>? _sessionSignals;

  /// This PC's game session (at most one). It stays even after the end, for
  /// the outcome, until it is closed with [closeSession].
  SessionController? get session => _session;

  /// True if a server is running (or starting) on this PC.
  bool get hosting => _session?.active ?? false;

  /// Starts a session on [space] (already linked to a folder) and goes to
  /// the session screen. With [force] it takes someone else's lock.
  Future<SessionController> play(String space, {bool force = false, LockHolder? expect}) async {
    final c = _client;
    final folder = folderOf(space);
    if (c == null || folder == null) throw StateError('server not linked');
    if (hosting) throw StateError('a session is already running');
    closeSession();
    final p = config.prefs;
    final s = SessionController(
      client: c,
      space: space,
      name: this.space(space)?.name ?? space,
      folder: folder,
      env: deps.session,
      processEnv: deps.env,
      prefs: ServerPrefs.fromPrefs(p, space),
      uploadLimit: UploadLimit.fromPrefs(
        p,
      ).bytesPerSecond((p[measuredUploadPref] as num?)?.toInt()),
      me: me?.name,
    );
    _session = s;
    s.addListener(_notify);
    _sessionSignals = s.signals.listen(_onSessionSignal);
    _route = ServerRoute(space);
    _notify();
    // a prefetch already running on this folder stops first (the screens
    // do it too, but not every path into here does); a new one sees the
    // session and skips it
    await spaceState(space).settle();
    unawaited(s.start(force: force, expect: expect));
    return s;
  }

  /// Forgets the finished (or cancelled) session.
  void closeSession() {
    final s = _session;
    if (s == null || s.active) return;
    _sessionSignals?.cancel();
    _sessionSignals = null;
    s.removeListener(_notify);
    s.dispose();
    _session = null;
    _notify();
  }

  /// Notification preference (key `notify.<name>`), with the design's
  /// defaults.
  bool notifyPref(String name) => config.prefs['notify.$name'] as bool? ?? name != 'everySave';

  /// «Do not disturb while playing»: while this PC
  /// hosts, only the session's problems get through.
  bool get quietInGame => config.prefs['notify.quietInGame'] == true;

  /// Notification [name] should be shown now: the preference is on and
  /// «Do not disturb while playing» does not stop it.
  bool shouldNotify(String name) =>
      notifyPref(name) && !(quietInGame && hosting && name != 'sessionProblems');

  /// Memory new servers start with (GB).
  int get defaultMemoryGb => (config.prefs['defaultMemoryGb'] as num?)?.toInt() ?? 6;

  String? _updateNotified;

  /// «MineSync update ready» notification, once per version. Not for the one
  /// found by the startup check: the dialog in the centre is already there.
  void _onUpdateReady() {
    final v = deps.platform.updates.ready;
    if (v == null || v == _updateNotified) return;
    _updateNotified = v;
    if (_updatePromptSeq == 0 || !shouldNotify('update')) return;
    unawaited(
      deps.platform.notifications.show(
        title: 'MineSync',
        body: AppStrings(lang).shell.updateReadyNotify(v),
      ),
    );
  }

  void _onSessionSignal(SessionSignal sig) {
    final s = _session;
    if (s == null) return;
    final t = AppStrings(lang).session;
    final ns = deps.platform.notifications;
    switch (sig) {
      case SignalSaved() when shouldNotify('everySave'):
        unawaited(ns.show(title: s.name, body: t.notifySaved));
      case SignalCrashed(:final crash) when shouldNotify('sessionProblems'):
        unawaited(ns.show(title: s.name, body: t.notifyCrashed(crash.restarting)));
      case SignalAlert(:final kind) when shouldNotify('sessionProblems'):
        unawaited(ns.show(title: s.name, body: t.notifyAlert(kind, s.name)));
      case SignalHubLost() when shouldNotify('sessionProblems'):
        unawaited(ns.show(title: s.name, body: t.hubLostTitle));
      case SignalEnded():
        final m = s.measuredUploadBps;
        if (m != null) unawaited(setPref(measuredUploadPref, m));
      default:
        break;
    }
  }

  // --- tests -----------------------------------------------------------------

  /// Sets the state without a network, for tests and screen previews.
  @visibleForTesting
  void debugSet({
    Connection? connection,
    HubInfo? hub,
    int? latencyMs,
    List<SpaceSummary>? spaces,
    List<HubEvent>? events,
    bool? olderEnd,
    Map<String, SpaceDetails>? details,
    AppRoute? route,
    DateTime? offlineSince,
  }) {
    if (connection != null) _connection = connection;
    if (hub != null) _hub = hub;
    if (latencyMs != null) _latencyMs = latencyMs;
    if (spaces != null) _spaces = spaces;
    if (offlineSince != null) _offlineSince = offlineSince;
    if (events != null) {
      _events.clear();
      _older.clear();
      _lastSeq = 0;
      events.forEach(_addEvent);
      _olderEnd = olderEnd ?? true;
    } else if (olderEnd != null) {
      _olderEnd = olderEnd;
    }
    if (details != null) _details.addAll(details);
    if (route != null) _route = route;
    _notify();
  }

  // --- notifications ---------------------------------------------------------

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// For tests: a client towards a fake hub, with no connection or live
  /// events.
  @visibleForTesting
  void debugSetClient(HubClient? c) => _client = c;

  /// For screen tests: a hand-prepared session.
  @visibleForTesting
  void debugSetSession(SessionController? s) {
    _session = s;
    s?.addListener(_notify);
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    deps.platform.updates.removeListener(_onUpdateReady);
    _sessionSignals?.cancel();
    _session?.removeListener(_notify);
    _session?.dispose();
    _poll?.cancel();
    _retry?.cancel();
    _worldPoll?.cancel();
    _spacesDebounce?.cancel();
    _sse?.cancel();
    _client?.close(force: true);
    for (final m in _modpacks.values) {
      m.dispose();
    }
    _newServer?.dispose();
    for (final s in _spaceStates.values) {
      s.dispose();
    }
    super.dispose();
  }
}

/// Provides the state to the widgets.
class AppStateScope extends InheritedNotifier<AppState> {
  const AppStateScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppStateScope>()!.notifier!;

  /// The state without depending on its changes (for callbacks).
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppStateScope>()!.notifier!;
}
