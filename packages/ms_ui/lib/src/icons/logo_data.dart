// The MineSync logo: a white block in a disc, an arrow up on one side and an
// arrow down on the other. Pure Dart only (no Flutter), so
// tool/export_icon.dart can also use it with `dart run`.
//
// The block is a true cube turned 45 degrees and seen from above, so its
// faces, and the squares of the arrows on them, keep exact proportions.
library;

import 'dart:math' as math;

/// Colours of the logo for one palette, as ARGB integers. Each arrow has a
/// contrast of at least 3 on its face, and the block on the disc.
final class MsLogoPalette {
  const MsLogoPalette({
    required this.disc,
    required this.top,
    required this.left,
    required this.right,
    required this.up,
    required this.down,
  });

  final int disc;
  final int top;
  final int left;
  final int right;

  /// The arrow on the left face.
  final int up;

  /// The arrow on the right face, lighter than [up].
  final int down;
}

const msLogoPrato = MsLogoPalette(
  disc: 0xff2f7d16,
  top: 0xffffffff,
  left: 0xffeff7ea,
  right: 0xffd6e8ca,
  up: 0xff1d5a0c,
  down: 0xff42921e,
);

const msLogoAbisso = MsLogoPalette(
  disc: 0xff6a4cc4,
  top: 0xffffffff,
  left: 0xfff3f0fc,
  right: 0xffded6f4,
  up: 0xff3d2494,
  down: 0xff8263d8,
);

const msLogoCrimson = MsLogoPalette(
  disc: 0xffbf2643,
  top: 0xffffffff,
  left: 0xfffdf0f1,
  right: 0xfff5d8db,
  up: 0xff74091f,
  down: 0xffd4435a,
);

/// A flat shape of the logo: a polygon in a square of side 1, y down.
typedef MsLogoShape = ({int color, List<(double, double)> points});

/// At most this many physical pixels: the simpler drawing, with a larger
/// block and thicker arrows.
const msLogoSmallMax = 32;

/// The shapes over the disc (centre 0.5, 0.5, radius 0.5), in painting order.
///
/// The first one is the outline of the whole block in the colour of the left
/// face: the others lie over it, so the disc never shows between two faces.
List<MsLogoShape> msLogoShapes(MsLogoPalette p, {bool small = false}) {
  // radius of the block, sine of the height of the eye, widths of the arrow
  // row by row from its tip, squares on a side of a face
  final (radius, sine, rows, grid) = small
      ? (228 / 512, .36, const [2, 4, 6, 2, 2, 2], 8)
      : (204 / 512, .42, const [2, 4, 6, 8, 2, 2, 2, 2, 2], 12);
  const half = math.sqrt1_2;
  final rise = half * sine;
  final edge = math.sqrt(1 - sine * sine);
  final k = radius / math.max(math.sqrt(half * half + edge * edge / 4), rise + edge / 2);
  final w = half * k, d = rise * k, v = edge * k;
  final y = .5 - v / 2;

  (double, double) left((double, double) q) => (.5 - w + w * q.$1, y + d * q.$1 + v * q.$2);
  (double, double) right((double, double) q) => (.5 + w * q.$1, y + d - d * q.$1 + v * q.$2);

  final arrow = _arrow(rows, grid);
  return [
    (
      color: p.left,
      points: [
        (.5 - w, y),
        (.5, y - d),
        (.5 + w, y),
        (.5 + w, y + v),
        (.5, y + d + v),
        (.5 - w, y + v),
      ],
    ),
    (color: p.top, points: [(.5 - w, y), (.5, y - d), (.5 + w, y), (.5, y + d)]),
    (color: p.right, points: [(.5, y + d), (.5 + w, y), (.5 + w, y + v), (.5, y + d + v)]),
    (color: p.up, points: [for (final q in arrow) left(q)]),
    (color: p.down, points: [for (final (x, t) in arrow) right((x, 1 - t))]),
  ];
}

/// Outline of the arrow up, centred on a face of side 1.
List<(double, double)> _arrow(List<int> rows, int grid) {
  final top = (grid - rows.length) / 2;
  final side = [
    for (final (i, n) in rows.indexed) ...[(n / 2, top + i), (n / 2, top + i + 1)],
  ];
  return [
    for (final (x, y) in side) (.5 + x / grid, y / grid),
    for (final (x, y) in side.reversed) (.5 - x / grid, y / grid),
  ];
}
