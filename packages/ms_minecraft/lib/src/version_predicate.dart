// Version predicates of Fabric and Quilt dependencies (`depends` in
// fabric.mod.json): `*`, `1.2.3` (equal), `=`, `>`, `>=`, `<`, `<=`, `~1.2`
// (same minor), `^1.2` (same major), `1.21.x` (wildcard), plus conditions
// separated by spaces (all true) and alternatives joined by `||` (at least
// one). Used to tell before launch whether a mod works with the server's
// loader and Minecraft.

/// True if [version] satisfies [predicate], false if not, null if either
/// cannot be understood (in that case nothing is blocked).
bool? satisfiesVersion(String version, String predicate) {
  final v = _Version.parse(version);
  if (v == null) return null;
  bool? any;
  for (final alt in predicate.split('||')) {
    final parts = alt.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) continue;
    bool? all = true;
    for (final p in parts) {
      final r = _one(v, p);
      if (r == null) {
        all = null;
        break;
      }
      if (!r) {
        all = false;
        break;
      }
    }
    if (all == true) return true;
    if (all == false) any ??= false;
  }
  return any;
}

bool? _one(_Version v, String p) {
  if (p == '*') return true;
  for (final op in const ['>=', '<=', '>', '<', '=', '~', '^']) {
    if (p.startsWith(op)) {
      final t = _Version.parse(p.substring(op.length));
      if (t == null) return null;
      final c = v.compareTo(t);
      return switch (op) {
        '>=' => c >= 0,
        '<=' => c <= 0,
        '>' => c > 0,
        '<' => c < 0,
        '=' => c == 0,
        // ~1.2.3: at least that, same major and minor
        '~' => c >= 0 && v.part(0) == t.part(0) && v.part(1) == t.part(1),
        // ^1.2.3: at least that, same major
        _ => c >= 0 && v.part(0) == t.part(0),
      };
    }
  }
  // 1.21.x: the parts before the wildcard equal
  final x = p.split('.');
  final w = x.indexWhere((s) => s == 'x' || s == 'X' || s == '*');
  if (w >= 0) {
    final head = _Version.parse(x.take(w).join('.'));
    if (head == null) return w == 0 ? true : null;
    for (var i = 0; i < w; i++) {
      if (v.part(i) != head.part(i)) return false;
    }
    return true;
  }
  final t = _Version.parse(p);
  return t == null ? null : v.compareTo(t) == 0;
}

/// Reduced semantic version: numeric parts, an optional pre-release tail
/// (`-beta.1`, older than the version without it) and no build metadata
/// (`+...`).
final class _Version implements Comparable<_Version> {
  _Version(this.parts, this.pre);

  static _Version? parse(String s) {
    var t = s.trim();
    final plus = t.indexOf('+');
    if (plus >= 0) t = t.substring(0, plus);
    String? pre;
    final dash = t.indexOf('-');
    if (dash >= 0) {
      pre = t.substring(dash + 1);
      t = t.substring(0, dash);
    }
    if (t.isEmpty) return null;
    final parts = <int>[];
    for (final p in t.split('.')) {
      final n = int.tryParse(p);
      if (n == null || n < 0) return null;
      parts.add(n);
    }
    return _Version(parts, pre);
  }

  final List<int> parts;
  final String? pre;

  int part(int i) => i < parts.length ? parts[i] : 0;

  @override
  int compareTo(_Version o) {
    final n = parts.length > o.parts.length ? parts.length : o.parts.length;
    for (var i = 0; i < n; i++) {
      final c = part(i).compareTo(o.part(i));
      if (c != 0) return c;
    }
    if (pre == o.pre) return 0;
    if (pre == null) return 1;
    if (o.pre == null) return -1;
    return pre!.compareTo(o.pre!);
  }
}
