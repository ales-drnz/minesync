// Exclusions of a space: glob patterns evaluated the same way by client
// and hub, on every operating system.
//
// Rules (separator always "/", case-insensitive comparison on all systems,
// so Windows and Linux exclude the same files):
//   - "name", "*.lock" (without "/")  → glob on the name at any depth;
//   - "a/b.txt", "config/*.bak"       → glob segment by segment from the root;
//   - "**" as a whole segment         → zero or more folders;
//   - in segments: "*", "?", classes "[abc]", "[a-z]", "[!x]".
// A file is excluded if a pattern matches its path or if one of its folders
// is excluded: the scan (which prunes folders) and the comparison with a
// manifest (which only sees files) always give the same answer.

/// System patterns, always active and not modifiable.
const List<String> systemExclusions = ['.minesync*', '.minesync*/**', '*.minesyncpart'];

/// Default exclusions of the `minecraft` profile.
const List<String> minecraftExclusions = [
  // diagnostics and files regenerated at every start
  'logs/**', 'crash-reports/**', 'debug/**', 'spark/**',
  'hs_err_pid*.log', 'replay_pid*.log', '*.hprof',
  // usercache.json and usernamecache.json are synchronized: they give the
  // hub the player names
  // the world lock copied to another machine makes the server think the
  // world is already open
  '*.lock',
  // loader caches: they are regenerated and contain valid jars only there
  '.fabric/**', '.mixin.out/**', '.cache/**',
  // automatic backups of backup mods
  'backups/**', 'simplebackups/**', 'ftbbackups/**', 'ftbbackups2/**',
  'aroma1997/**', 'world_backup*/**',
  // libraries/, versions/ and bundled runtimes are NOT excluded: on Forge and
  // NeoForge the installer creates libraries/ and without it the server does
  // not start.
  // system files
  '.DS_Store', '._*', 'Thumbs.db', 'desktop.ini',
  '.Spotlight-V100/**', '.Trashes/**', r'$RECYCLE.BIN/**',
  '.git/**',
];

/// Default exclusions of the `generic` profile.
const List<String> genericExclusions = ['.DS_Store', 'Thumbs.db', 'desktop.ini', '.git/**'];

final class _Pattern {
  _Pattern(this.raw, this.segs, this.prune);

  /// The pattern as written (without surrounding spaces).
  final String raw;
  final List<String> segs;

  /// The pattern may exclude a whole folder: those ending in "/**" and exact
  /// names without wildcards. A glob on the name such as "*.lock" excludes
  /// only files.
  final bool prune;
}

/// Compiled set of exclusions.
final class Exclusions {
  /// Compiles [patterns] (plus the system ones). Empty lines and "#"
  /// comments are ignored.
  factory Exclusions(Iterable<String> patterns) {
    final out = <_Pattern>[];
    for (final raw in [...systemExclusions, ...patterns]) {
      final written = raw.trim();
      var p = written.replaceAll(r'\', '/');
      if (p.isEmpty || p.startsWith('#')) continue;
      while (p.startsWith('/')) {
        p = p.substring(1);
      }
      p = p.toLowerCase();
      if (p.startsWith('**/')) {
        final rest = p.substring(3);
        if (rest.isNotEmpty && !rest.contains('/')) p = rest;
      }
      if (!p.contains('/')) {
        out.add(_Pattern(written, ['**', p], !_hasWildcard(p)));
      } else {
        out.add(_Pattern(written, p.split('/'), p.endsWith('/**')));
      }
    }
    return Exclusions._(out);
  }

  Exclusions._(this._patterns);

  final List<_Pattern> _patterns;

  /// True if the file [path] is excluded.
  bool excludes(String path) => firstMatch(path) != null;

  /// The first pattern (as written) that excludes the file [path], or null.
  /// First the patterns that match the path, then those that exclude one of
  /// its folders; on a tie, in list order (system ones first).
  String? firstMatch(String path) {
    final segs = _norm(path);
    for (final p in _patterns) {
      if (_globSegs(p.segs, 0, segs, 0)) return p.raw;
    }
    for (var i = 1; i < segs.length; i++) {
      final dir = segs.sublist(0, i);
      for (final p in _patterns) {
        if (p.prune && _globSegs(p.segs, 0, dir, 0)) return p.raw;
      }
    }
    return null;
  }

  /// True if the whole folder [path] is excluded (to prune the scan).
  bool excludesDir(String path) => _dirExcluded(_norm(path));

  bool _dirExcluded(List<String> segs) {
    for (final p in _patterns) {
      if (p.prune && _globSegs(p.segs, 0, segs, 0)) return true;
    }
    return false;
  }

  static List<String> _norm(String path) {
    var p = path.replaceAll(r'\', '/').toLowerCase();
    while (p.startsWith('/')) {
      p = p.substring(1);
    }
    while (p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    return p.split('/');
  }
}

bool _hasWildcard(String s) => s.contains('*') || s.contains('?') || s.contains('[');

bool _globSegs(List<String> pat, int pi, List<String> segs, int si) {
  while (pi < pat.length) {
    if (pat[pi] == '**') {
      if (pi == pat.length - 1) return true;
      for (var k = si; k <= segs.length; k++) {
        if (_globSegs(pat, pi + 1, segs, k)) return true;
      }
      return false;
    }
    if (si >= segs.length) return false;
    if (!globMatch(pat[pi], segs[si])) return false;
    pi++;
    si++;
  }
  return si == segs.length;
}

/// Glob on a single segment: "*" (any sequence), "?" (one character),
/// classes "[...]" with ranges and negation "!" or "^". A malformed pattern
/// (unclosed class) matches nothing.
bool globMatch(String pattern, String name) {
  final p = pattern.runes.toList();
  final s = name.runes.toList();
  var pi = 0, si = 0;
  var starP = -1, starS = 0;
  while (si < s.length) {
    if (pi < p.length) {
      final c = p[pi];
      if (c == 0x2a /* * */ ) {
        starP = pi++;
        starS = si;
        continue;
      }
      if (c == 0x3f /* ? */ ) {
        pi++;
        si++;
        continue;
      }
      if (c == 0x5b /* [ */ ) {
        final r = _matchClass(p, pi, s[si]);
        if (r == null) return false;
        if (r.$1) {
          pi = r.$2;
          si++;
          continue;
        }
      } else if (c == s[si]) {
        pi++;
        si++;
        continue;
      }
    }
    if (starP >= 0) {
      pi = starP + 1;
      si = ++starS;
      continue;
    }
    return false;
  }
  while (pi < p.length && p[pi] == 0x2a) {
    pi++;
  }
  return pi == p.length;
}

/// Compares [ch] with the class starting at p[start] ("["). Returns
/// (matches, index after "]") or null if the class is not closed.
(bool, int)? _matchClass(List<int> p, int start, int ch) {
  var i = start + 1;
  var negate = false;
  if (i < p.length && (p[i] == 0x21 || p[i] == 0x5e)) {
    negate = true;
    i++;
  }
  var matched = false;
  var first = true;
  while (i < p.length && (p[i] != 0x5d || first)) {
    first = false;
    final lo = p[i];
    if (i + 2 < p.length && p[i + 1] == 0x2d && p[i + 2] != 0x5d) {
      if (ch >= lo && ch <= p[i + 2]) matched = true;
      i += 3;
    } else {
      if (ch == lo) matched = true;
      i++;
    }
  }
  if (i >= p.length) return null;
  return (matched != negate, i + 1);
}
