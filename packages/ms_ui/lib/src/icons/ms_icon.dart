// The icon and logo widgets.
import 'package:flutter/widgets.dart';

import '../shape/pixel_cells.dart';
import '../shape/pixel_grid.dart';
import '../theme.dart';
import 'icon_data.dart';
import 'logo_data.dart';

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

/// The MineSync logo: blocks over a ring in a disc, in the colours of the palette, the
/// same in dark and light. Up to [msLogoSmallMax] physical pixels it is a
/// simpler drawing.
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
    final box = g.px(size);
    final logo = CustomPaint(
      size: Size.square(g.phys(box)),
      painter: _LogoPainter(
        msLogoPaletteOf(palette ?? MsTheme.of(context).palette),
        small: box <= msLogoSmallMax,
      ),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: logo);
    return Semantics(label: semanticLabel, image: true, child: logo);
  }
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter(this.palette, {required this.small});

  final MsLogoPalette palette;
  final bool small;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    canvas.drawCircle(Offset(s / 2, s / 2), s / 2, Paint()..color = Color(palette.disc));
    for (final (:color, :grow, :points) in msLogoShapes(palette, small: small)) {
      final paint = Paint()
        ..color = Color(color)
        ..strokeWidth = grow * 2 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final at = [for (final (x, y) in points) Offset(x * s, y * s)];
      switch (at) {
        case [final c]:
          canvas.drawCircle(c, grow * s, paint);
        case [final a, final b]:
          canvas.drawLine(a, b, paint);
        default:
          final path = Path()..addPolygon(at, true);
          canvas
            ..drawPath(path, paint)
            ..drawPath(path, paint..style = PaintingStyle.stroke);
      }
    }
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.palette != palette || old.small != small;
}
