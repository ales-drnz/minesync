// Drawings of servers and players.
import 'package:flutter/widgets.dart';

import '../shape/drawings.dart';
import '../shape/pixel_cells.dart';
import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';

/// The picture of a server, drawn from its [id]: 8 by 8 cells of [cell] dp (4 in
/// navigation, 12 on a slab), so 32 to 96 dp. A custom [image] takes the same
/// size and corners. It is decorative: the name is beside it.
class MsTile extends StatelessWidget {
  const MsTile({super.key, required this.id, this.cell = 12, this.image});

  final String id;
  final double cell;
  final ImageProvider? image;

  @override
  Widget build(BuildContext context) {
    final corners = MsCorners.all(cell >= 12 ? 3 : (cell > 4 ? 2 : 1));
    final (art, colors) = msTileArt(id);
    final drawn = PixelCells(art, cell: cell, colors: colors, corners: corners);
    if (image == null) return drawn;
    final g = PixelScope.of(context);
    return ExcludeSemantics(
      child: MsSurface(
        corners: corners,
        clip: true,
        child: Image(
          image: image!,
          width: g.phys(g.px(cell) * 8),
          height: g.phys(g.px(cell) * 8),
          fit: BoxFit.cover,
          filterQuality: FilterQuality.none,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => drawn,
        ),
      ),
    );
  }
}

/// The face of a player, drawn from the [name]: 8 by 8 cells of [cell] dp, 4,
/// 5 or 6. Named for a screen reader unless [decorative], where the name is
/// beside it.
class MsAvatar extends StatelessWidget {
  const MsAvatar(this.name, {super.key, this.cell = 5, this.decorative = false});

  final String name;
  final double cell;
  final bool decorative;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final av = [c.av1, c.av2, c.av3, c.av4, c.av5, c.av6, c.av7, c.av8];
    final (art, a, b) = msFaceArt(name);
    final face = PixelCells(
      art,
      cell: cell,
      colors: [av[a], av[b], const Color(0xff14160f)],
      corners: MsCorners.all(cell > 4 ? 2 : 1),
    );
    return decorative ? face : Semantics(image: true, label: name, child: face);
  }
}

/// The faces of who is online, 4 dp apart; read as the list of names.
class MsAvatars extends StatelessWidget {
  const MsAvatars(this.names, {super.key, this.cell = 4});

  final List<String> names;
  final double cell;

  @override
  Widget build(BuildContext context) => Semantics(
    label: names.join(', '),
    child: ExcludeSemantics(
      child: Wrap(
        spacing: PixelScope.of(context).d(4),
        runSpacing: PixelScope.of(context).d(4),
        children: [for (final n in names) MsAvatar(n, cell: cell)],
      ),
    ),
  );
}

/// The land at the bottom right of a hero, in two tones of the slab, with a
/// window that is [lit] while somebody plays. `MsHero` cuts it to its shape.
class MsLandscape extends StatelessWidget {
  const MsLandscape({
    super.key,
    required this.id,
    required this.colors,
    this.lit = false,
    this.cell = 8,
    this.house = 74,
  });

  final String id;
  final MsSlabColors colors;
  final bool lit;

  /// 8 dp, or 16 on the first run.
  final double cell;

  /// Cells between the house and the right edge.
  final int house;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: OverflowBox(
      alignment: Alignment.bottomRight,
      minWidth: 0,
      minHeight: 0,
      maxWidth: double.infinity,
      maxHeight: double.infinity,
      child: PixelCells(
        msLandArt(id, lit: lit, house: house),
        cell: cell,
        colors: [msBlend(colors.relief, .45, colors.slab), colors.relief, colors.accent],
      ),
    ),
  );
}
