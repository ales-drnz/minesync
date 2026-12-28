// The icon and logo widgets.
import 'package:flutter/widgets.dart';

import '../shape/pixel_cells.dart';
import '../shape/pixel_grid.dart';
import '../theme.dart';
import 'icon_data.dart';
import 'icons.g.dart';

/// A pixel icon from [MsIcons]: 8 by 8 cells of 2, 3, 4 or 6 dp for a [size]
/// of 16, 24, 32 or 48, in the colour of the text around.
class MsIcon extends StatelessWidget {
  const MsIcon(this.icon, {super.key, this.size = 24, this.color, this.semanticLabel});

  final MsIconData icon;

  /// Side in dp.
  final double size;

  /// Instead of the colour of the nearest [IconTheme].
  final Color? color;

  /// What it says to a screen reader; without it the icon is decorative.
  final String? semanticLabel;

  /// Width on screen of an icon of [size] dp: its cells are whole pixels, so it
  /// can be more than the size.
  static double widthOf(BuildContext context, [double size = 24]) {
    final g = PixelScope.of(context);
    return g.phys(g.px(size / 8) * 8);
  }

  @override
  Widget build(BuildContext context) {
    final box = _MonoCells(
      icon,
      cell: size / 8,
      color: color ?? IconTheme.of(context).color ?? MsTheme.colorsOf(context).onSurface,
    );
    if (semanticLabel == null) return ExcludeSemantics(child: box);
    return Semantics(label: semanticLabel, image: true, child: box);
  }
}

class _MonoCells extends StatelessWidget {
  const _MonoCells(this.icon, {required this.cell, required this.color});

  final MsIconData icon;
  final double cell;
  final Color color;

  static final _arts = <MsIconData, MsCellArt>{};

  @override
  Widget build(BuildContext context) {
    final art = _arts[icon] ??= MsCellArt(icon.width, icon.height, [
      for (var i = 0; i < icon.runs.length; i += 3) ...[
        icon.runs[i],
        icon.runs[i + 1],
        icon.runs[i + 2],
        0,
      ],
    ]);
    return PixelCells(art, cell: cell, colors: [color]);
  }
}

/// Logo colours of [palette].
MsLogoPalette msLogoPaletteOf(MsPalette palette) => switch (palette) {
  MsPalette.prato => msLogoPrato,
  MsPalette.abisso => msLogoAbisso,
  MsPalette.crimson => msLogoCrimson,
};

/// The MineSync logo.
///
/// The drawing is chosen by the physical size of the box: the 16, 32 or 64 grid
/// at the largest whole scale that fits, centred (see [logoLayout]); from 48
/// pixels up, where no whole scale fills the box, the large drawing sampled at
/// the nearest pixel does. The colours follow the palette and do not change
/// between dark and light.
class MsLogo extends StatelessWidget {
  const MsLogo({super.key, this.size = 32, this.palette, this.semanticLabel = 'MineSync'});

  /// Side in dp.
  final double size;

  /// Instead of the palette of the theme.
  final MsPalette? palette;

  /// Null makes the logo decorative.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final roles = msLogoPaletteOf(palette ?? MsTheme.of(context).palette).roles;
    final box = g.px(size);
    final l = logoLayout(msLogoArt, box);
    final fit = box >= 48 && l.art.width * l.scale < box;
    final logo = SizedBox.square(
      dimension: g.phys(box),
      child: Center(
        child: PixelCells(
          fit ? _sampled(box) : MsCellArt(l.art.width, l.art.height, l.art.runs),
          cell: (fit ? 1 : l.scale) * 4 / g.cell,
          colors: [for (final c in roles) Color(c)],
        ),
      ),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: logo);
    return Semantics(label: semanticLabel, image: true, child: logo);
  }

  static final _fits = <int, MsCellArt>{};

  static MsCellArt _sampled(int box) => _fits[box] ??= MsCellArt.fromRows([
    for (var y = 0; y < box; y++)
      [for (var x = 0; x < box; x++) msLogoArt.grid64.roleAt(x * 64 ~/ box, y * 64 ~/ box)],
  ]);
}
