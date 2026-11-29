// Validazione dei percorsi dei manifest: la stessa regola su client e hub,
// applicata a tutto ciò che si manda e si riceve. Un percorso valido è anche
// creabile su Windows, macOS e Linux.
import 'dart:convert';

import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Lunghezza massima di un percorso, in byte UTF-8.
const int maxPathBytes = 1024;

/// Prefisso riservato alle cartelle di stato di MineSync: mai sincronizzato.
const String reservedPrefix = '.minesync';

const _forbiddenChars = '<>:"|?*\\';

final _reservedDevice = RegExp(
  r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$',
  caseSensitive: false,
);

/// Motivo per cui un percorso non è valido.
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

/// Ritorna null se [path] è valido, altrimenti il primo problema trovato.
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

/// Vero se [path] è valido.
bool isValidPath(String path) => checkPath(path) == null;

/// Chiave di confronto per le collisioni di maiuscole/minuscole: due
/// percorsi con la stessa chiave diventerebbero lo stesso file su Windows e
/// macOS. Si usa la forma NFC in minuscolo (sufficiente per i nomi reali).
String caseFoldKey(String path) => unorm.nfc(path).toLowerCase();

/// Coppie di percorsi in collisione su Windows e macOS: stessa [caseFoldKey],
/// una cartella scritta con maiuscole diverse da quelle di un percorso
/// precedente (`World/a` e `world/b`), o un file con il nome di una cartella
/// (`Mods` e `mods/x.jar`, anche `a` e `a/b`). Il secondo elemento della
/// coppia è il percorso che collide con uno visto prima (il primo); un
/// percorso in collisione non conta per i successivi. Vuoto se nessuna.
List<(String, String)> caseCollisions(Iterable<String> paths) {
  // chiave → percorso che l'ha registrata, per i file e per le cartelle
  // (di una cartella si tiene anche la grafia, per confrontarla)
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
    // cartelle dalla più profonda: una già vista con la stessa grafia
    // garantisce che anche le superiori siano a posto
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

/// Posizioni dei `/` in [s].
List<int> _slashes(String s) => [
  for (var i = 0; i < s.length; i++)
    if (s.codeUnitAt(i) == 0x2f) i,
];

/// Confronto tra percorsi nell'ordine dei byte UTF-8, che coincide con
/// l'ordine dei code point (non con quello delle unità UTF-16 di Dart).
int comparePaths(String a, String b) {
  final ia = a.runes.iterator, ib = b.runes.iterator;
  while (true) {
    final ha = ia.moveNext(), hb = ib.moveNext();
    if (!ha || !hb) return (ha ? 1 : 0) - (hb ? 1 : 0);
    final d = ia.current - ib.current;
    if (d != 0) return d;
  }
}
