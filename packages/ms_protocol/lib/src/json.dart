// Decoding helpers for the Admin, history and world models: strict, like
// those of models.dart. A missing or wrongly typed required field is a
// FormatException; an optional field may be missing (or null), but if
// present it must have the right type. Not exported by the package.
import 'models.dart' show obj;

bool boolean(Map<String, Object?> m, String k) {
  final v = m[k];
  return v is bool ? v : throw FormatException('$k: expected a boolean');
}

/// Number (integer or decimal) as a double.
double number(Map<String, Object?> m, String k) {
  final v = m[k];
  return v is num ? v.toDouble() : throw FormatException('$k: expected a number');
}

String? optStr(Map<String, Object?> m, String k) {
  final v = m[k];
  if (v == null || v is String) return v as String?;
  throw FormatException('$k: expected a string');
}

int? optInt(Map<String, Object?> m, String k) {
  final v = m[k];
  if (v == null || v is int) return v as int?;
  throw FormatException('$k: expected an integer');
}

bool? optBool(Map<String, Object?> m, String k) {
  final v = m[k];
  if (v == null || v is bool) return v as bool?;
  throw FormatException('$k: expected a boolean');
}

/// Optional object: null if missing.
Map<String, Object?>? optObj(Map<String, Object?> m, String k) =>
    m[k] == null ? null : obj(m[k], k);

/// Required list of objects decoded with [f].
List<T> listOf<T>(Map<String, Object?> m, String k, T Function(Object?) f) {
  final v = m[k];
  if (v is! List<Object?>) throw FormatException('$k: expected a list');
  return [for (final e in v) f(e)];
}

/// Optional list: empty if missing.
List<T> optListOf<T>(Map<String, Object?> m, String k, T Function(Object?) f) =>
    m[k] == null ? const [] : listOf(m, k, f);

/// String → integer map (e.g. topics per space).
Map<String, int> intMap(Map<String, Object?> m, String k) {
  final v = m[k];
  if (v == null) return const {};
  final o = obj(v, k);
  return {
    for (final e in o.entries)
      e.key: e.value is int
          ? e.value! as int
          : throw FormatException('$k.${e.key}: expected an integer'),
  };
}

/// Value of an enum from its name.
T enumOf<T extends Enum>(List<T> values, Object? v, String what) =>
    values.firstWhere((e) => e.name == v, orElse: () => throw FormatException('unknown $what: $v'));
