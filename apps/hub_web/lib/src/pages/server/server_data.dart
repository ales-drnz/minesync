// Server data shared between the tabs: detail (settings, exclusions, space),
// HEAD world and session statistics. They stay in memory when moving between
// tabs and reread themselves when the HEAD (new save) or the lock (session
// opened or closed) changes live.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';

import '../../api/hub_api.dart';
import '../../l10n/l10n.dart';
import '../../state/hub_state.dart';

/// State of a load: value, error or in progress.
final class Loaded<T> {
  const Loaded._(this.value, this.error);
  const Loaded.loading() : this._(null, null);

  final T? value;
  final Object? error;
}

final class ServerData extends ChangeNotifier {
  ServerData._(this.api, this.id);

  final HubApi api;
  final String id;

  static final _cache = Expando<Map<String, ServerData>>();

  /// The data of [id] for the [app] state (one per server, as long as the state
  /// lives).
  static ServerData of(HubState app, String id) =>
      (_cache[app] ??= <String, ServerData>{})[id] ??= ServerData._(app.api, id);

  Loaded<SpaceDetails> details = const Loaded.loading();
  Loaded<WorldInfo> world = const Loaded.loading();
  Loaded<SpaceStats> stats = const Loaded.loading();

  bool _started = false;
  String? _head;
  String? _lock;
  int _connections = 0;

  /// Aligns the data with the live summary [sp]: rereads what changed. Called
  /// on every page build (it costs a comparison). What failed is reread when
  /// [connections] of the state grows.
  void sync(SpaceSummary? sp, int connections) {
    final back = connections != _connections;
    _connections = connections;
    final head = sp?.headDigest;
    final l = sp?.lock;
    final lock = l == null ? '' : '${l.memberId}/${l.since}/${l.stale}';
    if (!_started) {
      _started = true;
      _head = head;
      _lock = lock;
      reload();
      return;
    }
    if (back) _retry();
    if (sp == null) return;
    if (head != _head) {
      _head = head;
      _lock = lock;
      reload();
    } else if (lock != _lock) {
      _lock = lock;
      _load(() => api.stats(id), (v) => stats = v);
      _load(() => api.space(id), (v) => details = v);
    }
  }

  /// Rereads everything.
  Future<void> reload() => Future.wait([
    _load(() => api.space(id), (v) => details = v),
    _load(() => api.world(id), (v) => world = v),
    _load(() => api.stats(id), (v) => stats = v),
  ]);

  void _retry() {
    if (details.error != null) reloadDetails();
    if (world.error != null) _load(() => api.world(id), (v) => world = v);
    if (stats.error != null) _load(() => api.stats(id), (v) => stats = v);
  }

  /// Rereads only the detail (after an edit from Administration).
  Future<void> reloadDetails() => _load(() => api.space(id), (v) => details = v);

  /// Replaces the detail with a PATCH response.
  void setDetails(SpaceDetails d) {
    details = Loaded._(d, null);
    notifyListeners();
  }

  Future<void> _load<T>(Future<T> Function() f, void Function(Loaded<T>) set) async {
    try {
      final v = await f();
      set(Loaded._(v, null));
    } on Object catch (e) {
      set(Loaded._(null, e));
    }
    notifyListeners();
  }
}

/// Provides the server data to the tabs.
class ServerDataScope extends InheritedNotifier<ServerData> {
  const ServerDataScope({super.key, required ServerData data, required super.child})
    : super(notifier: data);

  static ServerData of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ServerDataScope>()!.notifier!;
}

/// Whole hours from milliseconds ("61 h"); under an hour the short duration.
String hoursOf(FormatStrings f, int ms) {
  final d = Duration(milliseconds: ms);
  return d.inHours < 1 ? f.duration(d) : '${d.inHours} h';
}
