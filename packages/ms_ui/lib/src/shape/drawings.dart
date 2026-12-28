// Drawings made from a name: the same name always gives the same drawing, on
// every platform and in every version.
import 'dart:math' as math;

import 'package:flutter/widgets.dart' show Color;

import 'pixel_cells.dart';

// 32 bit multiplication in two halves: on the web an int is a double and the
// whole product would lose its last bits
int _mul(int a, int b) {
  final hi = (a >>> 16) & 0xffff;
  return ((((hi * b) & 0xffff) * 0x10000) + (a & 0xffff) * b) & 0xffffffff;
}

/// FNV-1a of the UTF-16 units of [text].
int msHash(String text) {
  var h = 2166136261;
  for (final u in text.codeUnits) {
    h = _mul(h ^ u, 16777619);
  }
  return h;
}

/// Numbers from 0 to 1 that follow [seed].
double Function() _random(int seed) {
  var h = seed;
  return () {
    h = (_mul(h ^ (h >>> 15), 2246822507) + 0x9e3779b9) & 0xffffffff;
    return (h ^ (h >>> 13)) / 4294967296;
  };
}

/// The eight worlds: sky, sun, top, middle, deep.
const _worlds = <String, List<Color>>{
  'survival': [
    Color(0xffa9d3ea),
    Color(0xfffff3c4),
    Color(0xff5fae35),
    Color(0xff8a5e3b),
    Color(0xff6d4a30),
  ],
  'creative': [
    Color(0xffcfd6dd),
    Color(0xffffffff),
    Color(0xff8f98a1),
    Color(0xff6f7780),
    Color(0xff565d66),
  ],
  'adventure': [
    Color(0xff8fc4b7),
    Color(0xffffe2a6),
    Color(0xffd0703c),
    Color(0xffab5530),
    Color(0xff85402a),
  ],
  'winter': [
    Color(0xffb9c9ee),
    Color(0xffffffff),
    Color(0xffeef4fb),
    Color(0xff9fb4d6),
    Color(0xff6f86ad),
  ],
  'sky': [
    Color(0xfff3b9a0),
    Color(0xfffff0c9),
    Color(0xff7a9a48),
    Color(0xff8d6a4b),
    Color(0xff6a4f3a),
  ],
  'hard': [
    Color(0xff3d3550),
    Color(0xfff0c96a),
    Color(0xff8c3f4c),
    Color(0xff6b2f3c),
    Color(0xff4c222d),
  ],
  'lab': [
    Color(0xffe3d9c4),
    Color(0xffd8543c),
    Color(0xffb9a27c),
    Color(0xff93805f),
    Color(0xff6f6047),
  ],
  'coast': [
    Color(0xff9fdbe6),
    Color(0xfffff7d0),
    Color(0xffecd89b),
    Color(0xffd0b475),
    Color(0xff4b9bb5),
  ],
};

/// The world of a server in 8 by 8 cells, from its id.
(MsCellArt, List<Color>) msTileArt(String id) {
  final h0 = msHash(id);
  final colors = _worlds[id] ?? _worlds.values.elementAt(h0 % 8);
  final next = _random(h0);
  final rows = List.generate(8, (_) => List.filled(8, 0));
  var h = 3 + (next() * 2).floor();
  final sun = 1 + (next() * 5).floor();
  rows[1][sun] = rows[1][sun + 1] = 1;
  for (var x = 0; x < 8; x++) {
    if (x > 0 && next() < .55) h = (h + (next() < .5 ? 1 : -1)).clamp(2, 5);
    for (var y = 8 - h; y < 8; y++) {
      rows[y][x] = y == 8 - h ? 2 : (y > 6 ? 4 : 3);
    }
  }
  return (MsCellArt.fromRows(rows), colors);
}

/// The face of a player in 8 by 8 cells, from the name: colours 0 and 1 are
/// those of the two indices returned, 2 is the eyes.
(MsCellArt, int, int) msFaceArt(String name) {
  final h = msHash(name);
  final a = h % 8;
  final b = (a + 1 + (h >>> 3) % 7) % 8;
  final top = 1 + (h >>> 7) % 2;
  final fringe = (h >>> 9) % 3;
  int cell(int x, int y) {
    final m = math.min(x, 7 - x);
    if (y >= 3 && y < 5 && m == 2) return 2;
    final hair = switch (fringe) {
      0 => m < 1,
      1 => m > 1,
      _ => m == 1,
    };
    if (y < top || (y == top && hair) || (y == 6 && m > 1)) return 1;
    return 0;
  }

  return (
    MsCellArt.fromRows([
      for (var y = 0; y < 8; y++) [for (var x = 0; x < 8; x++) cell(x, y)],
    ]),
    a,
    b,
  );
}

/// The land behind a hero in 200 by 24 cells: 0 the far terrace, 1 the near
/// one, 2 a lit window. [house] is the distance of the house from the right.
MsCellArt msLandArt(String id, {required bool lit, int house = 74}) {
  const w = 200, r = 24;
  final next = _random(msHash('${id}land'));
  final g = List.generate(r, (_) => List.filled(w, -1));
  List<int> ridge(int color, int base, int rise, int step) {
    var h = base;
    final tops = List.filled(w, 0);
    for (var x = w - 1; x >= 0; x--) {
      final want = base + rise * math.max(0.0, 1 - (w - 1 - x) / 80);
      if ((w - x) % step == 0) h += next() < .5 + (want - h) * .18 ? 1 : -1;
      h = h.clamp(1, 18);
      tops[x] = h;
      for (var y = r - h; y < r; y++) {
        g[y][x] = color;
      }
    }
    return tops;
  }

  ridge(0, 1, 11, 3);
  final top = ridge(1, 1, 5, 4);
  // three trees
  var x = w - house - 1;
  for (var i = 0; i < 3; i++) {
    x -= 6 + (next() * 4).floor();
    final b = r - top[x];
    for (var k = -1; k <= 1; k++) {
      g[b - 3][x + k] = g[b - 4][x + k] = 1;
    }
    g[b - 1][x] = g[b - 2][x] = g[b - 5][x] = 1;
  }
  // the house and its two windows
  final hx = w - house;
  final b = r - top[hx];
  for (var k = 0; k < 6; k++) {
    for (var y = b - 4; y < r; y++) {
      g[y][hx + k] = 1;
    }
  }
  for (var k = 1; k < 5; k++) {
    g[b - 5][hx + k] = 1;
  }
  g[b - 6][hx + 2] = g[b - 6][hx + 3] = 1;
  g[b - 3][hx + 2] = g[b - 3][hx + 3] = lit ? 2 : 0;
  return MsCellArt.fromRows(g);
}
