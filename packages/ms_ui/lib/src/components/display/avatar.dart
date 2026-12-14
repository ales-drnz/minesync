// Generated avatar (.ms-avatar, --sm, --lg, .ms-avatar-stack): symmetric
// 8×8 face computed from the name's hash, two colours of the avatar palette
// (--ms-av-1…8) and fixed eyes. No skin: every face is original.
import 'package:flutter/widgets.dart';

import '../../pixel/grid.dart';
import '../../pixel/render.dart';
import '../../theme.dart';
import '../../tokens.g.dart';

/// Avatar size (outer side, padding included).
enum MsAvatarSize {
  /// `.ms-avatar--sm`: 28 px, padding 2.
  small,

  /// `.ms-avatar`: 40 px, padding 4.
  medium,

  /// `.ms-avatar--lg`: 72 px, padding 4.
  large,
}

/// Deterministic 8×8 face derived from a name.
@immutable
class MsAvatarFace {
  const MsAvatarFace._(this.cells, this.primary, this.secondary);

  /// Face for [name] (case and surrounding spaces do not matter).
  factory MsAvatarFace.of(String name) {
    final h = _fnv1a(name.trim().toLowerCase());
    final primary = h % 8;
    var secondary = (h >> 3) % 7;
    if (secondary >= primary) secondary++;
    // Face bits: 6 rows × 4 columns (left half, then mirrored),
    // mouth/neck: 2 rows × 3 inner columns.
    var bits = _mix(h);
    final cells = List<int>.filled(64, 0);
    for (var y = 0; y < 6; y++) {
      for (var x = 0; x < 4; x++) {
        // the forehead (row 0) is almost always full, as in the canvas faces
        final on = y == 0 ? (bits & 3) != 0 : (bits & 1) == 1;
        bits = y == 0 ? bits >> 2 : bits >> 1;
        if (on) cells[y * 8 + x] = cells[y * 8 + 7 - x] = 1;
      }
    }
    var low = _mix(h ^ 0x9e3779b9);
    for (var y = 6; y < 8; y++) {
      for (var x = 1; x < 4; x++) {
        final on = (low & 1) == 1;
        low >>= 1;
        if (on) cells[y * 8 + x] = cells[y * 8 + 7 - x] = 2;
      }
    }
    // cheeks next to the eyes always full, so the eyes read well
    for (final i in const [2 * 8 + 1, 2 * 8 + 3, 2 * 8 + 4, 2 * 8 + 6]) {
      cells[i] = 1;
    }
    // fixed eyes: columns 2 and 5, rows 2 and 3
    for (final i in const [2 * 8 + 2, 3 * 8 + 2, 2 * 8 + 5, 3 * 8 + 5]) {
      cells[i] = 3;
    }
    return MsAvatarFace._(List.unmodifiable(cells), primary, secondary);
  }

  /// 0 empty, 1 main colour, 2 secondary colour, 3 eyes; row by row from
  /// the top.
  final List<int> cells;

  /// Indices (0…7) into the --ms-av-1…8 palette.
  final int primary;
  final int secondary;

  /// Eye colour (fixed in all schemes, as in the canvas).
  static const eyeColor = Color(0xFF14100A);

  static int _fnv1a(String s) {
    var h = 0x811c9dc5;
    for (final u in s.codeUnits) {
      h ^= u;
      h = _mul32(h, 0x01000193);
    }
    return h;
  }

  static int _mix(int x) {
    x = _mul32(x ^ (x >> 16), 0x45d9f3b);
    x = _mul32(x ^ (x >> 16), 0x45d9f3b);
    return x ^ (x >> 16);
  }

  /// Product modulo 2^32, equal on the VM and on the web: in JavaScript a
  /// product above 2^53 loses its low digits, so it is multiplied by
  /// 16-bit halves (each partial product stays below 2^49).
  static int _mul32(int a, int b) {
    final lo = (a & 0xffff) * b;
    final hi = (((a >> 16) & 0xffff) * b) & 0xffff;
    return (lo + hi * 0x10000) & 0xffffffff;
  }
}

/// Colour --ms-av-[i+1] of the scheme.
Color msAvatarColor(MsColors c, int i) =>
    [c.av1, c.av2, c.av3, c.av4, c.av5, c.av6, c.av7, c.av8][i % 8];

(double, double) _geometry(MsAvatarSize s) => switch (s) {
  MsAvatarSize.small => (28, 2),
  MsAvatarSize.medium => (40, 4),
  MsAvatarSize.large => (72, 4),
};

/// Avatar generated from the player's name, in an inset slot with an
/// outline. The face cells are whole physical pixels and centred.
class MsAvatar extends StatelessWidget {
  const MsAvatar(this.name, {super.key, this.size = MsAvatarSize.medium, this.semanticLabel});

  final String name;
  final MsAvatarSize size;

  /// Label for assistive technologies (e.g. "Avatar di alice");
  /// without it, the avatar is decorative.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final face = MsAvatarFace.of(name);
    final (side, pad) = _geometry(size);
    final box = PixelBox(
      width: side + 4,
      height: side + 4,
      repaintKey: (name, size, c),
      painter: (p0, w, h) {
        final g = p0.g;
        final p = p0.shiftPhys(g.unitPx, g.unitPx); // 2 px margin for the outline
        p.ring(0, 0, side, side, c.pxOutline);
        p.rect(0, 0, side, side, c.inset);
        p.bevel(side, side, c.pxLight, c.pxShadow, inverted: true);
        final innerPhys = ((side - 2 * pad) / 2 * g.unitPx).round();
        final cell = innerPhys ~/ 8;
        final off = (pad / 2 * g.unitPx).round() + (innerPhys - 8 * cell) ~/ 2;
        final colors = [
          null,
          msAvatarColor(c, face.primary),
          msAvatarColor(c, face.secondary),
          MsAvatarFace.eyeColor,
        ];
        for (var y = 0; y < 8; y++) {
          for (var x = 0; x < 8; x++) {
            final col = colors[face.cells[y * 8 + x]];
            if (col != null) p.rectPhys(off + x * cell, off + y * cell, cell, cell, col);
          }
        }
      },
    );
    if (semanticLabel == null) return ExcludeSemantics(child: box);
    return Semantics(image: true, label: semanticLabel, child: box);
  }
}

/// Stack of overlapping avatars (`.ms-avatar-stack`): adjacent outlines
/// merge into one.
class MsAvatarStack extends StatelessWidget {
  const MsAvatarStack({
    super.key,
    required this.names,
    this.size = MsAvatarSize.small,
    this.semanticLabel,
  });

  final List<String> names;
  final MsAvatarSize size;

  /// Label for the whole group (e.g. "3 online: alice, bob, carol").
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final (side, _) = _geometry(size);
    final n = names.length;
    final stack = SizedBox(
      width: n == 0 ? 0 : g.d(n * side + 4),
      height: g.d(side + 4),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < n; i++)
            Positioned(
              left: g.d(i * side),
              top: 0,
              child: MsAvatar(names[i], size: size),
            ),
        ],
      ),
    );
    return Semantics(label: semanticLabel, container: semanticLabel != null, child: stack);
  }
}
