// Pixel grid: converts "design pixels" (the px of ms.css) into Flutter
// logical pixels so that every "system pixel" (--ms-px = 2 design px)
// corresponds to a WHOLE number of physical pixels.
//
//   unitPx = max(1, floor(dpr * 2))   physical pixels per unit (2 design px)
//   unit   = unitPx / dpr             logical pixels per unit
//
// dpr 1.0 -> 2 physical (scale 1.00), 1.25 -> 2 (scale 0.80),
// dpr 1.5 -> 3 (scale 1.00), 2.0 -> 4 (scale 1.00).
// With the "nearest" policy 1.25 -> 3 (scale 1.20). The product policy is
// "floor" plus the "interface size" setting ([step]): each step adds or
// removes one physical pixel per unit.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

enum PixelPolicy { floor, nearest }

@immutable
class PixelGrid {
  const PixelGrid._(this.dpr, this.unitPx, this.policy);

  factory PixelGrid.forDpr(double dpr, {PixelPolicy policy = PixelPolicy.floor, int step = 0}) {
    final raw = dpr * 2;
    final n = policy == PixelPolicy.floor ? (raw + 1e-6).floor() : (raw + 1e-6).round();
    return PixelGrid._(dpr, math.max(1, n + step), policy);
  }

  final double dpr;

  /// Physical pixels per unit (= 2 design px).
  final int unitPx;
  final PixelPolicy policy;

  /// Logical pixels per unit.
  double get unit => unitPx / dpr;

  /// Effective scale factor relative to the design (1.0 = nominal size).
  double get scale => unitPx / (2 * dpr);

  /// Design pixels -> logical pixels. Exact (a multiple of physical pixels)
  /// for even values; odd values fall on half units.
  double d(num designPx) => designPx / 2 * unit;

  /// Whole physical pixels -> logical pixels.
  double phys(num physicalPx) => physicalPx / dpr;

  /// Rounds a logical value to the nearest physical pixel.
  double snap(double logical) => (logical * dpr).roundToDouble() / dpr;

  /// Rounds up to a whole multiple of the unit.
  double ceilToUnit(double logical) => (logical / unit - 1e-6).ceilToDouble() * unit;

  /// Rounds to the nearest multiple of the unit.
  double roundToUnit(double logical) => (logical / unit).roundToDouble() * unit;

  @override
  bool operator ==(Object other) =>
      other is PixelGrid && other.dpr == dpr && other.unitPx == unitPx;

  @override
  int get hashCode => Object.hash(dpr, unitPx);

  @override
  String toString() => 'PixelGrid(dpr: $dpr, unitPx: $unitPx, scale: $scale)';
}

/// Provides the grid to descendants. If [grid] is null it derives it from
/// the view's devicePixelRatio.
class PixelScope extends StatelessWidget {
  const PixelScope({super.key, this.grid, required this.child});

  final PixelGrid? grid;
  final Widget child;

  static PixelGrid of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<_PixelScopeData>();
    if (s != null) return s.grid;
    return PixelGrid.forDpr(MediaQuery.devicePixelRatioOf(context));
  }

  @override
  Widget build(BuildContext context) {
    final g = grid ?? PixelGrid.forDpr(MediaQuery.devicePixelRatioOf(context));
    return _PixelScopeData(grid: g, child: child);
  }
}

class _PixelScopeData extends InheritedWidget {
  const _PixelScopeData({required this.grid, required super.child});
  final PixelGrid grid;
  @override
  bool updateShouldNotify(_PixelScopeData old) => old.grid != grid;
}

/// Computes the offset (in logical pixels) that brings the origin of [box]
/// onto the nearest physical pixel, taking scroll and transforms into
/// account.
Offset pixelSnapDelta(RenderBox box, PixelGrid g) {
  final p = box.localToGlobal(Offset.zero);
  return Offset(g.snap(p.dx) - p.dx, g.snap(p.dy) - p.dy);
}
