// The MineSync logo: a white block joined to three smaller ones, over a ring in
// a disc. Pure Dart only (no Flutter), so tool/export_icon.dart can also use it
// with `dart run`.
//
// Blocks are regular hexagons, the outline of a cube seen from a corner. The
// three small ones stand at 0, 120 and 240 degrees, the edges of the large one
// are cuts between them.
library;

import 'dart:math' as math;

/// Colours of the logo for one palette, as ARGB integers.
final class MsLogoPalette {
  const MsLogoPalette({required this.disc, required this.ring, this.mark = 0xffffffff});

  final int disc;

  /// Between [disc] and [mark].
  final int ring;

  /// The blocks and their links.
  final int mark;
}

const msLogoPrato = MsLogoPalette(disc: 0xff2f7d16, ring: 0xff8dbd7c);
const msLogoAbisso = MsLogoPalette(disc: 0xff6a4cc4, ring: 0xffad9ddf);
const msLogoCrimson = MsLogoPalette(disc: 0xffbf2643, ring: 0xffdc8898);

/// A flat shape of the logo in a square of side 1, y down: everything within
/// [grow] of the convex figure with these [points]. One point makes a circle,
/// two a line with round ends, more a polygon with round corners.
typedef MsLogoShape = ({int color, double grow, List<(double, double)> points});

/// At most this many physical pixels: the simpler drawing, with thicker lines.
const msLogoSmallMax = 32;

/// The shapes over the disc (centre 0.5, 0.5, radius 0.5), in painting order.
List<MsLogoShape> msLogoShapes(MsLogoPalette p, {bool small = false}) {
  // in units of 1/1024 of the side, the grid of the family's icons
  const orbit = 307.0, corner = 10.0;
  final (ring, gap, block, node, link, cut) = small
      ? (56.0, 30.0, 208.0, 98.0, 60.0, 50.0)
      : (52.0, 26.0, 196.0, 88.0, 48.0, 22.0);

  (double, double) at((double, double) c, int degrees, double r) {
    final a = degrees * math.pi / 180;
    return (c.$1 + r * math.sin(a), c.$2 - r * math.cos(a));
  }

  MsLogoShape shape(int color, double grow, List<(double, double)> points) => (
    color: color,
    grow: grow / 1024,
    points: [for (final (x, y) in points) (x / 1024, y / 1024)],
  );

  // round corners stay inside the hexagon of radius r
  MsLogoShape hexagon(int color, (double, double) c, double r, [double around = 0]) => shape(
    color,
    corner + around,
    [for (var d = 0; d < 360; d += 60) at(c, d, r - corner * 2 / math.sqrt(3))],
  );

  const centre = (512.0, 512.0);
  final nodes = [
    for (final d in const [0, 120, 240]) at(centre, d, orbit),
  ];
  return [
    shape(p.ring, orbit + ring / 2, [centre]),
    shape(p.disc, orbit - ring / 2, [centre]),
    for (final n in nodes) hexagon(p.disc, n, node, gap),
    for (final n in nodes) shape(p.mark, link / 2, [centre, n]),
    hexagon(p.mark, centre, block),
    for (final n in nodes) hexagon(p.mark, n, node),
    for (final d in const [60, 180, 300]) shape(p.disc, cut / 2, [centre, at(centre, d, block)]),
  ];
}
