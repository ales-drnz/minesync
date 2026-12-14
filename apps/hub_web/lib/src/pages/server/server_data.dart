// Server data shared between the tabs: detail (settings, exclusions, space),
// HEAD world and session statistics. They stay in memory when moving between
// tabs and reread themselves when the HEAD (new save) or the lock (session
// opened or closed) changes live. Parts shared by the tabs: +~− counts, copy,
// numbers.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../api/hub_api.dart';
import '../../l10n/l10n.dart';
import '../../shell/feedback.dart';
import '../../state/hub_state.dart';

/// State of a load: value, error or in progress.
final class Loaded<T> {
  const Loaded._(this.value, this.error);
  const Loaded.loading() : this._(null, null);

  final T? value;
  final Object? error;

  bool get loading => value == null && error == null;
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

  /// Aligns the data with the live summary [sp]: rereads what changed. Called
  /// on every page build (it costs a comparison).
  void sync(SpaceSummary? sp) {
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

/// Colored "+2 ~31 −0", with the sentence for screen readers.
class ChangeCounts extends StatelessWidget {
  const ChangeCounts({super.key, required this.stats});
  final GenerationStats stats;

  @override
  Widget build(BuildContext context) {
    final s = context.s.server;
    return Semantics(
      label: s.changesLabel(stats.added, stats.changed, stats.removed),
      excludeSemantics: true,
      child: MsRow(
        gap: 8,
        wrap: false,
        children: [
          MsText.mono('+${stats.added}', tone: MsTextTone.ok),
          MsText.mono('~${stats.changed}', tone: MsTextTone.warn),
          MsText.mono('−${stats.removed}', tone: MsTextTone.err),
        ],
      ),
    );
  }
}

/// A value to copy: mono text and "Copia" button.
class CopyValue extends StatelessWidget {
  const CopyValue({super.key, required this.value, required this.copyLabel, this.strong = false});

  final String value;

  /// Label for screen readers ("Copia indirizzo fisso").
  final String copyLabel;
  final bool strong;

  // as in the app («Come entrare»): the value in its dark box and «Copia»
  // outside, on the right, square and equally tall (44)
  @override
  Widget build(BuildContext context) => MsRow(
    gap: 8,
    children: [
      MsSlot(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: MsText.mono(value, weight: strong ? 700 : null),
      ),
      MsTooltip(
        message: context.s.common.copy,
        child: MsButton.icon(
          icon: const MsIcon(MsIcons.copy),
          semanticLabel: copyLabel,
          onPressed: () => copyText(context, value),
        ),
      ),
    ],
  );
}

/// Loading or error box with "Riprova".
class LoadState extends StatelessWidget {
  const LoadState({super.key, required this.error, required this.onRetry, this.title});

  final Object? error;
  final VoidCallback onRetry;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    if (error == null) {
      return const MsStack(
        gap: 12,
        children: [MsSkeleton.title(), MsSkeleton.text(), MsSkeleton.short()],
      );
    }
    return MsAlert(
      tone: MsAlertTone.err,
      title: title ?? s.server.loadError,
      text: errorText(s, error!),
      actions: [
        MsButton(
          label: s.common.retry,
          size: MsButtonSize.sm,
          icon: const MsIcon(MsIcons.refresh),
          onPressed: onRetry,
        ),
      ],
    );
  }
}

/// The lock is live (someone is hosting or saving right now).
bool liveLock(SpaceSummary? sp) => sp?.lock != null && !sp!.lock!.stale;
