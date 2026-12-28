// Strict reading of the JSON fields that must be there, for the pack and the
// Modrinth models (not exported). What to do with a missing or odd optional
// field differs between the two, so each keeps its own readers for those.

Map<String, Object?> jsonObject(Object? v, String what) =>
    v is Map<String, Object?> ? v : throw FormatException('$what: expected an object');

String jsonString(Map<String, Object?> m, String k) {
  final v = m[k];
  return v is String ? v : throw FormatException('$k: expected a string');
}
