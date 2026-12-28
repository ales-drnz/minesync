// Admin area data: settings, members, Telegram, disk usage, system and the
// servers' own values, loaded together when a section opens and reread when an
// event that changes them arrives (even from another admin). Edits go through
// per-field drafts: autosave after a short pause (PATCH per section with only
// the changed fields) or immediately with «Save and apply».
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';

import '../../state/hub_state.dart';

/// Limits of the numeric fields (the same as the hub's, protocol.md
/// "Settings").
const Map<String, (int, int)> fieldRanges = {
  'members.trustHours': (0, 8760),
  'members.refreshSeconds': (10, 3600),
  'history.keepLast': (1, 10000),
  'history.keepHours': (0, 8760),
  'history.keepDays': (0, 3650),
  'disk.minFreeGiB': (0, 100000),
  'disk.minFreePercent': (0, 50),
  'sessions.autosaveMinutes': (1, 1440),
  'sessions.autostopMinutes': (1, 1440),
  'sessions.crashRestarts': (0, 10),
  'protection.massDeletePercent': (1, 100),
  'protection.massDeleteMinFiles': (0, 100000000),
  'stats.sessionsKept': (1, 1000),
  'telegram.coalesceMinutes': (0, 60),
  'telegram.pushWarnMinutes': (5, 1440),
};

/// Maximum length of the hub name.
const maxHubName = 40;

/// "Fake" section for the Telegram settings, which have their own endpoint
/// (`PATCH /telegram`).
const telegramSection = 'telegram';

/// Deep equality for draft values (lists of patterns).
bool sameValue(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!sameValue(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is num && b is num) return a == b;
  return a == b;
}

final class AdminData extends ChangeNotifier {
  AdminData(this.app, {this.debounce = const Duration(milliseconds: 1200)}) {
    _lastSeq = _newestSeq();
    _connections = app.connections;
    app.addListener(_onApp);
  }

  final HubState app;

  /// Pause after the last edit before autosaving.
  final Duration debounce;

  /// Called after a successful save (how many fields) or a failed one.
  void Function(int fields)? onSaved;
  void Function(Object error)? onSaveError;

  HubSettings? settings;
  Object? settingsError;
  MemberList? members;
  Object? membersError;
  TelegramStatus? telegram;
  Object? telegramError;
  HubUsage? usage;
  Object? usageError;
  SystemInfo? system;
  Object? systemError;

  /// Details of the servers (own values), loaded with [loadDetails].
  Map<String, SpaceDetails>? details;

  /// The servers [details] were last asked for: on a direct link they arrive
  /// after this page.
  List<String>? _asked;
  bool _detailsFailed = false;

  bool _disposed = false;
  int _lastSeq = 0;
  int _connections = 0;

  // --- loading --------------------------------------------------------------

  /// Loads everything in parallel; a piece that fails does not stop the others.
  Future<void> load() => Future.wait([
    reloadSettings(),
    reloadMembers(),
    reloadTelegram(),
    reloadUsage(),
    reloadSystem(),
  ]);

  Future<void> _get<T>(
    Future<T> Function() f,
    void Function(T v) ok,
    void Function(Object e) ko,
  ) async {
    try {
      ok(await f());
    } on Object catch (e) {
      ko(e);
    } finally {
      _notify();
    }
  }

  Future<void> reloadSettings() => _get<HubSettings>(app.api.settings, (v) {
    settings = v;
    settingsError = null;
  }, (e) => settingsError = e);

  Future<void> reloadMembers() => _get<MemberList>(app.api.members, (v) {
    members = v;
    membersError = null;
  }, (e) => membersError = e);

  Future<void> reloadTelegram() => _get<TelegramStatus>(app.api.telegram, (v) {
    telegram = v;
    telegramError = null;
  }, (e) => telegramError = e);

  Future<void> reloadUsage() => _get<HubUsage>(app.api.usage, (v) {
    usage = v;
    usageError = null;
  }, (e) => usageError = e);

  Future<void> reloadSystem() => _get<SystemInfo>(app.api.system, (v) {
    system = v;
    systemError = null;
  }, (e) => systemError = e);

  /// Details of each server, to know which have their own values.
  Future<void> loadDetails() async {
    final asked = _asked = [for (final sp in app.spaces) sp.id];
    var failed = false;
    final out = <String, SpaceDetails>{};
    Future<void> one(String id) async {
      try {
        out[id] = await app.api.space(id);
      } on Object {
        // a server that does not respond counts as «Inherit»
        failed = true;
      }
    }

    await Future.wait(asked.map(one));
    // asked again in the meantime
    if (!identical(asked, _asked)) return;
    _detailsFailed = failed;
    details = out;
    _notify();
  }

  /// Servers with their own values in [section] (`sessions`, `history`,
  /// `protection`), with the overridden fields.
  List<(SpaceSummary, Map<String, Object?>)> overriding(String section) {
    final d = details;
    if (d == null) return const [];
    return [
      for (final sp in app.spaces)
        if (d[sp.id]?.overrides[section] case final Map<String, Object?> m when m.isNotEmpty)
          (sp, m),
    ];
  }

  /// Updates the ZTNET state after «Check now».
  void setZtnet(ZtnetStatus z) {
    final m = members;
    if (m != null) members = MemberList(members: m.members, ztnet: z);
    _notify();
  }

  void setTelegram(TelegramStatus t) {
    telegram = t;
    _notify();
  }

  // --- live events -----------------------------------------------------------

  int _newestSeq() => app.events.isEmpty ? 0 : app.events.first.seq;

  void _onApp() {
    final back = app.connections != _connections;
    _connections = app.connections;
    if (back) _retry();
    final asked = _asked;
    if (asked != null &&
        ((back && _detailsFailed) || !sameValue(asked, [for (final sp in app.spaces) sp.id]))) {
      unawaited(loadDetails());
    }
    final fresh = app.events.takeWhile((e) => e.seq > _lastSeq).toList();
    if (fresh.isEmpty) return;
    _lastSeq = fresh.first.seq;
    final types = {for (final e in fresh) e.type};
    if (types.contains(EventType.settings)) {
      final tg = fresh.any(
        (e) => e.type == EventType.settings && e.data['section'] == telegramSection,
      );
      unawaited(reloadSettings());
      if (tg) unawaited(reloadTelegram());
    }
    if (types.contains(EventType.memberRole) || types.contains(EventType.ztnet)) {
      unawaited(reloadMembers());
    }
    if (types.contains(EventType.telegramError)) unawaited(reloadTelegram());
    if (types.any(
      (t) =>
          t == EventType.gc ||
          t == EventType.push ||
          t == EventType.generationDelete ||
          t == EventType.spaceDelete ||
          t == EventType.disk,
    )) {
      unawaited(reloadUsage());
    }
    if (types.contains(EventType.spaceUpdate) && details != null) unawaited(loadDetails());
  }

  /// The hub answers again: what could not be read is read now.
  void _retry() {
    if (settingsError != null) unawaited(reloadSettings());
    if (membersError != null) unawaited(reloadMembers());
    if (telegramError != null) unawaited(reloadTelegram());
    if (usageError != null) unawaited(reloadUsage());
    if (systemError != null) unawaited(reloadSystem());
  }

  // --- drafts ----------------------------------------------------------------

  final _draft = <String, Map<String, Object?>>{};
  final _was = <String, Object?>{};

  /// Errors per field (`section.field`), local or returned by the hub.
  final errors = <String, String>{};

  /// What was typed in the fields whose value is not acceptable: it is still
  /// there after a visit to another section.
  final _typed = <String, String>{};
  Timer? _timer;
  bool _saving = false;

  /// The section and the fields being saved now.
  (String, Map<String, Object?>)? _sent;
  bool _again = false;
  bool get saving => _saving;

  /// The last save failed: nothing is tried again until the next edit.
  bool get failed => _failed;
  bool _failed = false;

  /// Fields waiting to be saved.
  int get pending => _draft.values.fold(0, (n, m) => n + m.length);

  /// Fields that cannot be saved as they are.
  int get invalid => _typed.length;

  String? typed(String section, String field) => _typed['$section.$field'];

  Map<String, Object?> _savedSection(String section) {
    if (section == telegramSection) {
      final t = telegram?.settings ?? const TelegramSettings();
      return {
        'enabled': t.enabled,
        'chat': t.chat ?? '',
        'language': t.language,
        'coalesceMinutes': t.coalesceMinutes,
        'pushWarnMinutes': t.pushWarnMinutes,
        for (final e in t.notify.toJson().entries) 'notify.${e.key}': e.value,
        for (final e in t.topics.entries) 'topics.${e.key}': '${e.value}',
      };
    }
    final all = (settings?.sections ?? const SettingsSections()).toJson();
    return _withPercent(section, all[section]! as Map<String, Object?>);
  }

  // the threshold is shown as a whole percentage: a derived field
  static Map<String, Object?> _withPercent(String section, Map<String, Object?> m) =>
      section == 'protection'
      ? {...m, 'massDeletePercent': ((m['massDeleteRatio']! as num) * 100).round()}
      : m;

  /// Value saved on the hub.
  Object? saved(String section, String field) {
    final v = _savedSection(section)[field];
    if (v == null && field.startsWith('topics.')) return '';
    return v;
  }

  /// Factory value («Default: …»).
  Object? defaultOf(String section, String field) {
    if (section == telegramSection) {
      const t = TelegramSettings();
      return switch (field) {
        'enabled' => t.enabled,
        'language' => t.language,
        'coalesceMinutes' => t.coalesceMinutes,
        'pushWarnMinutes' => t.pushWarnMinutes,
        _ when field.startsWith('notify.') => true,
        _ => null,
      };
    }
    final all = (settings?.defaults ?? const SettingsSections()).toJson();
    return _withPercent(section, all[section]! as Map<String, Object?>)[field];
  }

  /// Value shown: the draft if there is one, otherwise the saved one.
  Object? value(String section, String field) {
    final d = _draft[section];
    if (d != null && d.containsKey(field)) return d[field];
    return saved(section, field);
  }

  bool isDraft(String section, String field) => _draft[section]?.containsKey(field) ?? false;

  /// Changed in this visit: the value as it was before, otherwise null.
  ({Object? was})? modified(String section, String field) {
    final k = '$section.$field';
    if (!_was.containsKey(k)) return null;
    final was = _was[k];
    return sameValue(was, value(section, field)) ? null : (was: was);
  }

  String? errorOf(String section, String field) => errors['$section.$field'];

  /// New value of a field; [invalid] = error text if [v], as it was typed, is
  /// not acceptable (it is not saved).
  void set(String section, String field, Object? v, {String? invalid}) {
    final k = '$section.$field';
    final saved = this.saved(section, field);
    _was.putIfAbsent(k, () => saved);
    if (invalid != null) {
      errors[k] = invalid;
      _typed[k] = '$v';
      _draft[section]?.remove(field);
      if (_draft[section]?.isEmpty ?? false) _draft.remove(section);
      _notify();
      return;
    }
    errors.remove(k);
    _typed.remove(k);
    _failed = false;
    // while another value is on its way to the hub, the old one is a new edit
    final sent = _sent;
    final going = sent != null && sent.$1 == section && sent.$2.containsKey(field);
    if (sameValue(v, saved) && !going) {
      _draft[section]?.remove(field);
      if (_draft[section]?.isEmpty ?? false) _draft.remove(section);
    } else {
      (_draft[section] ??= {})[field] = v;
    }
    _schedule();
    _notify();
  }

  /// Forgets what is typed in a field that no longer matters.
  void dropTyped(String section, String field) {
    final k = '$section.$field';
    if (_typed.remove(k) == null) return;
    errors.remove(k);
    _notify();
  }

  /// Drops all the drafts («Cancel»).
  void discard() {
    _timer?.cancel();
    errors.clear();
    _typed.clear();
    _draft.clear();
    _failed = false;
    _notify();
  }

  void _schedule() {
    _timer?.cancel();
    if (_draft.isEmpty) return;
    _timer = Timer(debounce, () => unawaited(flush()));
  }

  /// Saves all the drafts right away, one PATCH per section.
  Future<void> flush() async {
    _timer?.cancel();
    if (_saving) {
      _again = true;
      return;
    }
    if (_draft.isEmpty) return;
    _saving = true;
    _failed = false;
    _notify();
    var done = 0;
    try {
      for (final section in _draft.keys.toList()) {
        final sent = Map<String, Object?>.of(_draft[section]!);
        _sent = (section, sent);
        try {
          if (section == telegramSection) {
            telegram = await app.api.patchTelegram(_telegramPatch(sent));
          } else {
            settings = await app.api.patchSettings(section, _wire(section, sent));
          }
          final d = _draft[section];
          if (d != null) {
            for (final e in sent.entries) {
              if (sameValue(d[e.key], e.value)) d.remove(e.key);
              errors.remove('$section.${e.key}');
            }
            if (d.isEmpty) _draft.remove(section);
          }
          done += sent.length;
        } on ApiError catch (e) {
          final f = e.details['field'];
          // '' = rejected by the hub: the field chooses the text
          if (e.code == ErrorCode.badRequest && f is String) {
            errors[_errorKey(section, f)] = '';
          }
          _failed = true;
          onSaveError?.call(e);
        } on Object catch (e) {
          _failed = true;
          onSaveError?.call(e);
          break;
        } finally {
          _sent = null;
          _dropSaved(section);
        }
      }
    } finally {
      _saving = false;
      _notify();
    }
    if (done > 0) onSaved?.call(done);
    // edits made while saving
    if (_again) {
      _again = false;
      unawaited(flush());
    }
  }

  /// Drops the drafts of [section] that are what the hub already has: put back
  /// while a save was running, which then failed.
  void _dropSaved(String section) {
    final d = _draft[section];
    d?.removeWhere((field, v) => sameValue(v, saved(section, field)));
    if (d?.isEmpty ?? false) _draft.remove(section);
  }

  /// Error key from `details.field` (`general.name`, `topics.x`).
  static String _errorKey(String section, String field) {
    if (section == telegramSection) return '$telegramSection.$field';
    if (field == 'protection.massDeleteRatio') return 'protection.massDeletePercent';
    return field.contains('.') ? field : '$section.$field';
  }

  static Map<String, Object?> _wire(String section, Map<String, Object?> d) {
    if (section != 'protection' || !d.containsKey('massDeletePercent')) return d;
    final out = Map<String, Object?>.of(d)..remove('massDeletePercent');
    out['massDeleteRatio'] = (d['massDeletePercent']! as int) / 100;
    return out;
  }

  TelegramPatch _telegramPatch(Map<String, Object?> d) {
    TelegramNotify? notify;
    if (d.keys.any((k) => k.startsWith('notify.'))) {
      bool n(String k) => value(telegramSection, 'notify.$k')! as bool;
      notify = TelegramNotify(
        open: n('open'),
        close: n('close'),
        alerts: n('alerts'),
        status: n('status'),
      );
    }
    Map<String, String>? topics;
    if (d.keys.any((k) => k.startsWith('topics.'))) {
      topics = {
        for (final sp in app.spaces)
          sp.id: (value(telegramSection, 'topics.${sp.id}') ?? '') as String,
      };
      topics.removeWhere((_, v) => v.trim().isEmpty);
    }
    return TelegramPatch(
      enabled: d['enabled'] as bool?,
      chat: d['chat'] as String?,
      language: d['language'] as String?,
      notify: notify,
      coalesceMinutes: d['coalesceMinutes'] as int?,
      pushWarnMinutes: d['pushWarnMinutes'] as int?,
      topics: topics,
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    // the remaining drafts are saved when leaving the area, without notifying
    // the widgets, which are gone; only a failure is still told
    _disposed = true;
    onSaved = null;
    if (_draft.isNotEmpty) unawaited(flush());
    _timer?.cancel();
    app.removeListener(_onApp);
    super.dispose();
  }
}

/// Share of the disk used, 0–1.
double diskUsed(DiskInfo d) => d.total <= 0 ? 0 : (1 - d.free / d.total).clamp(0.0, 1.0);

/// Provides the Admin area data to the sections.
class AdminScope extends InheritedNotifier<AdminData> {
  const AdminScope({super.key, required AdminData data, required super.child})
    : super(notifier: data);

  static AdminData of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AdminScope>()!.notifier!;

  static AdminData read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AdminScope>()!.notifier!;
}
