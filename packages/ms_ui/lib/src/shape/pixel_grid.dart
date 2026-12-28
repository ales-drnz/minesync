// The pixel grid: one cell is 4 dp, rounded to whole physical pixels.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Converts design pixels (dp) into logical pixels so that one cell of 4 dp is
/// a whole number of physical pixels: 4, 5, 6, 7 and 8 at 100, 125, 150, 175
/// and 200 %.
///
/// Multiples of 4 dp are always whole physical pixels. For anything thinner
/// (a 2 dp line, the cell of an icon) use [px] or [line], which round it.
@immutable
class PixelGrid {
  const PixelGrid._(this.dpr, this.cell);

  /// The grid of a view with [dpr] physical pixels per logical one. Each
  /// [step] of the interface size adds one physical pixel to the cell.
  factory PixelGrid.forDpr(double dpr, {int step = 0}) =>
      PixelGrid._(dpr, math.max(1, (4 * dpr).round() + step));

  /// Physical pixels per logical pixel.
  final double dpr;

  /// Physical pixels of one cell (4 dp).
  final int cell;

  /// Logical pixels of one cell.
  double get unit => cell / dpr;

  /// Size on screen compared with the design (1 at the normal size).
  double get scale => cell / (4 * dpr);

  /// [dp] in logical pixels.
  double d(num dp) => dp * unit / 4;

  /// [dp] in whole physical pixels, at least one.
  int px(num dp) => math.max(1, (dp * cell / 4).round());

  /// [dp] in logical pixels, rounded to whole physical ones (at least one).
  double line(num dp) => px(dp) / dpr;

  /// [physical] pixels in logical ones.
  double phys(num physical) => physical / dpr;

  /// [logical] rounded to the nearest physical pixel.
  double snap(double logical) => (logical * dpr).roundToDouble() / dpr;

  @override
  bool operator ==(Object other) => other is PixelGrid && other.dpr == dpr && other.cell == cell;

  @override
  int get hashCode => Object.hash(dpr, cell);

  @override
  String toString() => 'PixelGrid(dpr: $dpr, cell: $cell px)';
}

/// Gives the [PixelGrid] to the widgets below; `MsTheme` contains one.
class PixelScope extends InheritedWidget {
  const PixelScope({super.key, required this.grid, required super.child});

  final PixelGrid grid;

  /// The grid of [context], or the one of the view without a scope.
  static PixelGrid of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PixelScope>()?.grid ??
      PixelGrid.forDpr(MediaQuery.maybeDevicePixelRatioOf(context) ?? 1);

  @override
  bool updateShouldNotify(PixelScope old) => old.grid != grid;
}

/// Empty space of [width] by [height] dp.
class PixelGap extends StatelessWidget {
  const PixelGap(this.width, this.height, {super.key});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return SizedBox(width: g.d(width), height: g.d(height));
  }
}
