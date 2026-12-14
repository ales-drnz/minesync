// Validation of manifest paths: the same rule on client and hub, applied
// to everything that is sent and received. A valid path can also be created
// on Windows, macOS and Linux.
import 'dart:convert';

import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Maximum length of a path, in UTF-8 bytes.
const int maxPathBytes = 1024;

/// Prefix reserved for MineSync's state folders: never synchronized.
const String reservedPrefix = '.minesync';

const _forbiddenChars = '<>:"|?*\\';

final _reservedDevice = RegExp(
  r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$',
  caseSensitive: false,
);

/// Reason why a path is not valid.
enum PathProblem {
  empty,
  tooLong,
  notNfc,
  absolute,
  trailingSlash,
  emptySegment,
  dotSegment,
  controlChar,
  forbiddenChar,
  trailingDotOrSpace,
  reservedName,
  reservedPrefix,
}

/// Returns null if [path] is valid, otherwise the first problem found.
PathProblem? checkPath(String path) {
  if (path.isEmpty) return PathProblem.empty;
  if (utf8.encode(path).length > maxPathBytes) return PathProblem.tooLong;
  if (unorm.nfc(path) != path) return PathProblem.notNfc;
  if (path.startsWith('/')) return PathProblem.absolute;
  if (path.endsWith('/')) return PathProblem.trailingSlash;
  for (final unit in path.codeUnits) {
    if (unit < 0x20 || unit == 0x7f) return PathProblem.controlChar;
    if (_forbiddenChars.contains(String.fromCharCode(unit))) {
      return PathProblem.forbiddenChar;
    }
  }
  final segments = path.split('/');
  if (segments.first.toLowerCase().startsWith(reservedPrefix)) {
    return PathProblem.reservedPrefix;
  }
  for (final s in segments) {
    if (s.isEmpty) return PathProblem.emptySegment;
    if (s == '.' || s == '..') return PathProblem.dotSegment;
    if (s.endsWith('.') || s.endsWith(' ')) return PathProblem.trailingDotOrSpace;
    if (_reservedDevice.hasMatch(s)) return PathProblem.reservedName;
  }
  return null;
}

/// True if [path] is valid.
bool isValidPath(String path) => checkPath(path) == null;

/// Comparison key for upper/lower case collisions: two paths with the same
/// key would become the same file on Windows and macOS. The lowercase NFC
/// form is used (enough for real names).
String caseFoldKey(String path) => unorm.nfc(path).toLowerCase();

/// Pairs of paths colliding on Windows and macOS: same [caseFoldKey], a
/// folder written with different casing from that of a previous path
/// (`World/a` and `world/b`), or a file named like a folder (`Mods` and
/// `mods/x.jar`, also `a` and `a/b`). The second element of the pair is the
/// path that collides with one seen before (the first); a colliding path
/// does not count for the following ones. Empty if none.
List<(String, String)> caseCollisions(Iterable<String> paths) {
  // key → path that registered it, for files and for folders
  // (for a folder the spelling is kept too, to compare it)
  final files = <String, String>{};
  final dirs = <String, (String, String)>{};
  final out = <(String, String)>[];
  for (final p in paths) {
    final k = caseFoldKey(p);
    final prev = files[k] ?? dirs[k]?.$1;
    if (prev != null) {
      out.add((prev, p));
      continue;
    }
    // folders from the deepest: one already seen with the same spelling
    // guarantees that the upper ones are fine too
    final pCuts = _slashes(p), kCuts = _slashes(k);
    final fresh = <(String, String)>[];
    String? clash;
    for (var i = pCuts.length - 1; i >= 0; i--) {
      final dk = k.substring(0, kCuts[i]);
      final dp = p.substring(0, pCuts[i]);
      final file = files[dk];
      if (file != null) {
        clash = file;
        break;
      }
      final d = dirs[dk];
      if (d != null) {
        if (d.$2 != dp) clash = d.$1;
        break;
      }
      fresh.add((dk, dp));
    }
    if (clash != null) {
      out.add((clash, p));
      continue;
    }
    files[k] = p;
    for (final (dk, dp) in fresh) {
      dirs[dk] = (p, dp);
    }
  }
  return out;
}

/// Positions of the `/` in [s].
List<int> _slashes(String s) => [
  for (var i = 0; i < s.length; i++)
    if (s.codeUnitAt(i) == 0x2f) i,
];

/// Comparison of paths in UTF-8 byte order, which coincides with code point
/// order (not with Dart's UTF-16 unit order).
int comparePaths(String a, String b) {
  final ia = a.runes.iterator, ib = b.runes.iterator;
  while (true) {
    final ha = ia.moveNext(), hb = ib.moveNext();
    if (!ha || !hb) return (ha ? 1 : 0) - (hb ? 1 : 0);
    final d = ia.current - ib.current;
    if (d != 0) return d;
  }
}
