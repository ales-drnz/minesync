// Hub settings (settings.json): sections with a schema, validated on every
// write and applied immediately. The sessions, history and protection
// sections can be overridden per space (overrides in space.json). Telegram
// is not a section of this document: it has its own endpoints and file.
import 'package:ms_protocol/ms_protocol.dart';

/// A field of a section: type, allowed values and default.
final class _Field {
  const _Field.integer(this.name, this.def, {required int min, required int max})
    : kind = _Kind.integer,
      minV = min,
      maxV = max,
      choices = const [];
  const _Field.ratio(this.name, this.def)
    : kind = _Kind.ratio,
      minV = 0,
      maxV = 1,
      choices = const [];
  const _Field.text(this.name, this.def, {required int max})
    : kind = _Kind.text,
      minV = 1,
      maxV = max,
      choices = const [];
  const _Field.boolean(this.name, this.def)
    : kind = _Kind.boolean,
      minV = 0,
      maxV = 0,
      choices = const [];
  const _Field.choice(this.name, this.def, this.choices) : kind = _Kind.choice, minV = 0, maxV = 0;
  const _Field.patterns(this.name, this.def)
    : kind = _Kind.patterns,
      minV = 0,
      maxV = 500,
      choices = const [];

  final String name;
  final Object def;
  final _Kind kind;
  final num minV;
  final num maxV;
  final List<String> choices;

  /// The validated value, or an error message.
  (Object?, String?) check(Object? v) {
    switch (kind) {
      case _Kind.integer:
        if (v is! int) return (null, 'expected an integer');
        if (v < minV || v > maxV) return (null, 'must be between $minV and $maxV');
        return (v, null);
      case _Kind.ratio:
        if (v is! num) return (null, 'expected a number');
        final d = v.toDouble();
        if (!(d > 0 && d <= 1)) return (null, 'must be greater than 0 and at most 1');
        return (d, null);
      case _Kind.text:
        if (v is! String) return (null, 'expected a string');
        final t = v.trim();
        if (t.isEmpty || t.runes.length > maxV) return (null, 'must be 1 to $maxV characters');
        if (t.codeUnits.any((c) => c < 0x20 || c == 0x7f)) {
          return (null, 'control characters are not allowed');
        }
        return (t, null);
      case _Kind.boolean:
        if (v is! bool) return (null, 'expected true or false');
        return (v, null);
      case _Kind.choice:
        if (v is! String || !choices.contains(v)) {
          return (null, 'must be one of ${choices.join(', ')}');
        }
        return (v, null);
      case _Kind.patterns:
        if (v is! List<Object?> || v.any((e) => e is! String)) {
          return (null, 'expected a list of patterns');
        }
        if (v.length > maxV) return (null, 'at most $maxV patterns');
        final out = <String>[];
        for (final e in v.cast<String>()) {
          if (e.contains('\n') || e.contains('\r') || e.contains('\x00')) {
            return (null, 'a pattern cannot contain line breaks');
          }
          final t = e.trim();
          if (t.isEmpty) continue;
          if (t.length > 256) return (null, 'a pattern can be at most 256 characters');
          // the system patterns always apply and are not part of the list
          if (systemExclusions.contains(t)) continue;
          out.add(t);
        }
        return (List<String>.unmodifiable(out), null);
    }
  }
}

enum _Kind { integer, ratio, text, boolean, choice, patterns }

/// Schema of the sections, in the order of the Admin area
/// ([settingsSections]). The defaults are those of [SettingsSections] in
/// ms_protocol.
const Map<String, List<_Field>> _schema = {
  'general': [
    _Field.text('name', 'MineSync', max: 40),
    _Field.choice('language', 'auto', hubLanguages),
  ],
  'members': [
    _Field.integer('trustHours', 24, min: 0, max: 8760),
    _Field.integer('refreshSeconds', 30, min: 10, max: 3600),
  ],
  'history': [
    _Field.integer('keepLast', 30, min: 1, max: 10000),
    _Field.integer('keepHours', 24, min: 0, max: 24 * 365),
    _Field.integer('keepDays', 7, min: 0, max: 3650),
  ],
  'disk': [
    _Field.integer('minFreeGiB', 1, min: 0, max: 100000),
    _Field.integer('minFreePercent', 2, min: 0, max: 50),
  ],
  'sessions': [
    _Field.integer('autosaveMinutes', 5, min: 1, max: 1440),
    _Field.boolean('autostop', true),
    _Field.integer('autostopMinutes', 30, min: 1, max: 1440),
    _Field.integer('crashRestarts', 2, min: 0, max: 10),
    _Field.boolean('portTest', true),
  ],
  'protection': [
    _Field.ratio('massDeleteRatio', 0.5),
    _Field.integer('massDeleteMinFiles', 20, min: 0, max: 100000000),
  ],
  'exclusions': [
    _Field.patterns('minecraft', minecraftExclusions),
    _Field.patterns('generic', genericExclusions),
  ],
  'stats': [_Field.integer('sessionsKept', 40, min: 1, max: 1000)],
};

/// Sections that a space can override.
final Set<String> overridableSections = overridableSettingsSections.toSet();

/// Settings document, immutable.
final class Settings {
  Settings._(this._data);

  /// All the default values.
  factory Settings.defaults() => Settings._({
    for (final s in _schema.entries) s.key: {for (final f in s.value) f.name: f.def},
  });

  /// Loads the saved sections: missing or invalid fields take the default
  /// (a file written by a future version does not block the hub).
  factory Settings.fromJson(Object? json) {
    final base = Settings.defaults()._data;
    if (json is Map<String, Object?>) {
      for (final s in _schema.entries) {
        final sec = json[s.key];
        if (sec is! Map<String, Object?>) continue;
        for (final f in s.value) {
          if (!sec.containsKey(f.name)) continue;
          final (v, err) = f.check(sec[f.name]);
          if (err == null) base[s.key]![f.name] = v!;
        }
      }
    }
    return Settings._(base);
  }

  final Map<String, Map<String, Object>> _data;

  /// The sections as JSON (shape of [SettingsSections]).
  Map<String, Object?> toJson() => {
    for (final s in _data.entries) s.key: Map<String, Object>.of(s.value),
  };

  /// Typed view.
  late final SettingsSections sections = SettingsSections.fromJson(toJson());

  /// A section (copy).
  Map<String, Object?> section(String name) => Map.of(_data[name] ?? const {});

  String get hubName => _data['general']!['name']! as String;
  String get language => _data['general']!['language']! as String;
  int get keepLast => _data['history']!['keepLast']! as int;
  int get keepHours => _data['history']!['keepHours']! as int;
  int get keepDays => _data['history']!['keepDays']! as int;
  double get massDeleteRatio => _data['protection']!['massDeleteRatio']! as double;
  int get massDeleteMinFiles => _data['protection']!['massDeleteMinFiles']! as int;
  DiskSettings get disk => sections.disk;
  MembersSettings get members => sections.members;
  int get sessionsKept => _data['stats']!['sessionsKept']! as int;

  /// Exclusions of profile [p] (without the system ones).
  List<String> exclusionsOf(Profile p) => sections.exclusions.of(p);

  /// The overridable sections of a space.
  SpaceSettings get spaceSettings => SpaceSettings(
    sessions: sections.sessions,
    history: sections.history,
    protection: sections.protection,
  );

  /// New settings with [patch] applied to section [name]. Throws
  /// [ApiError] `not_found` for an unknown section, `bad_request` for an
  /// unknown or invalid field (`details.field`).
  Settings patched(String name, Object? patch) {
    if (!_schema.containsKey(name)) {
      throw ApiError(ErrorCode.notFound, 'no such settings section: $name');
    }
    return withValues(name, validateSection(name, patch));
  }

  /// New settings with the already validated [values] in section [name].
  Settings withValues(String name, Map<String, Object> values) {
    final out = {for (final s in _data.entries) s.key: Map<String, Object>.of(s.value)};
    out[name]!.addAll(values);
    return Settings._(out);
  }

  /// Effective values of a space: these settings plus [overrides].
  Settings withOverrides(Map<String, Object?> overrides) {
    if (overrides.isEmpty) return this;
    final out = {for (final s in _data.entries) s.key: Map<String, Object>.of(s.value)};
    for (final e in overrides.entries) {
      final sec = e.value;
      if (!overridableSections.contains(e.key) || sec is! Map<String, Object?>) continue;
      for (final f in _schema[e.key]!) {
        if (!sec.containsKey(f.name)) continue;
        final (v, err) = f.check(sec[f.name]);
        if (err == null) out[e.key]![f.name] = v!;
      }
    }
    return Settings._(out);
  }
}

/// True if [name] is a section of `PATCH /settings/{section}`.
bool isSettingsSection(String name) => _schema.containsKey(name);

/// Validates a partial update of section [name] and returns the normalized
/// values. Throws [ApiError] `bad_request`.
Map<String, Object> validateSection(String name, Object? patch, {String prefix = ''}) {
  final fields = _schema[name];
  if (fields == null) {
    throw ApiError(
      ErrorCode.badRequest,
      'unknown section: $name',
      details: {'field': '$prefix$name'},
    );
  }
  if (patch is! Map<String, Object?>) {
    throw ApiError(
      ErrorCode.badRequest,
      '$prefix$name: expected a JSON object',
      details: {'field': '$prefix$name'},
    );
  }
  final out = <String, Object>{};
  for (final e in patch.entries) {
    final f = fields.where((f) => f.name == e.key).firstOrNull;
    if (f == null) {
      throw ApiError(
        ErrorCode.badRequest,
        'unknown field $prefix$name.${e.key}',
        details: {'field': '$prefix$name.${e.key}'},
      );
    }
    final (v, err) = f.check(e.value);
    if (err != null) {
      throw ApiError(
        ErrorCode.badRequest,
        '$prefix$name.${e.key}: $err',
        details: {'field': '$prefix$name.${e.key}'},
      );
    }
    out[e.key] = v!;
  }
  return out;
}

/// Applies an update of a space's overrides to the current ones [current].
/// [patch] is `{sessions?, history?, protection?}`: every section present
/// replaces the saved one (absent fields = inherited; `{}` or null = whole
/// section inherited); sections not named stay as they are. Throws
/// [ApiError] `bad_request` (`details.field`
/// `overrides.<section>[.<field>]`).
Map<String, Object?> mergeOverrides(Map<String, Object?> current, Object? patch) {
  if (patch is! Map<String, Object?>) {
    throw const ApiError(
      ErrorCode.badRequest,
      'overrides: expected a JSON object',
      details: {'field': 'overrides'},
    );
  }
  final out = <String, Object?>{
    for (final e in current.entries)
      if (overridableSections.contains(e.key)) e.key: e.value,
  };
  for (final e in patch.entries) {
    if (!overridableSections.contains(e.key)) {
      throw ApiError(
        ErrorCode.badRequest,
        'overrides: section ${e.key} cannot be overridden',
        details: {'field': 'overrides.${e.key}'},
      );
    }
    final sec = e.value == null
        ? const <String, Object>{}
        : validateSection(e.key, e.value, prefix: 'overrides.');
    if (sec.isEmpty) {
      out.remove(e.key);
    } else {
      out[e.key] = sec;
    }
  }
  return out;
}

/// Values and fields changed by an update, for the `settings` event. For the
/// exclusions only the field names (the lists are long).
Map<String, Object?> settingsEventData(String section, Map<String, Object> values) => {
  'section': section,
  'fields': values.keys.toList(),
  if (section != 'exclusions') 'values': values,
};
