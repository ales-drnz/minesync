// Columns and grids that stack when they get too narrow.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../shape/pixel_grid.dart';
import 'equal_row.dart';
import 'stack.dart';

/// Columns with a weight each, one below the other when the narrowest would
/// be less than [minWidth] dp.
class MsColumns extends StatelessWidget {
  const MsColumns({
    super.key,
    required this.children,
    this.minWidth = 360,
    this.gap = 32,
    this.equal = false,
  });

  /// Weight and content.
  final List<(int, Widget)> children;
  final double minWidth;

  /// Between columns, and between them when they are stacked, in dp.
  final double gap;

  /// All as tall as the tallest.
  final bool equal;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final total = children.fold<int>(0, (a, e) => a + e.$1);
        final least = children.fold<int>(total, (a, e) => math.min(a, e.$1));
        final gaps = (children.length - 1) * g.d(gap);
        final kids = [for (final e in children) e.$2];
        if ((box.maxWidth - gaps) * least / total < g.d(minWidth)) {
          return MsStack(gap: gap, children: kids);
        }
        if (equal) {
          return MsEqualRow(gap: gap, flex: [for (final e in children) e.$1], children: kids);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: g.d(gap),
          children: [for (final e in children) Expanded(flex: e.$1, child: e.$2)],
        );
      },
    );
  }
}

/// As many equal columns as fit with at least [minWidth] dp each; the things of
/// a row are equally tall.
class MsAutoGrid extends StatelessWidget {
  const MsAutoGrid({
    super.key,
    required this.children,
    this.minWidth = 300,
    this.gap = 8,
    this.maxColumns,
  });

  final List<Widget> children;
  final double minWidth;

  /// In dp.
  final double gap;

  /// Not more than this many; without it, as many as there are children.
  final int? maxColumns;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final fit = !box.hasBoundedWidth
            ? children.length
            : (box.maxWidth + g.d(gap)) ~/ (g.d(minWidth) + g.d(gap));
        final cols = math.min(math.max(1, fit), math.max(1, maxColumns ?? children.length));
        return MsStack(
          gap: gap,
          children: [
            for (var i = 0; i < children.length; i += cols)
              MsEqualRow(
                gap: gap,
                children: [
                  for (var k = i; k < i + cols; k++)
                    k < children.length ? children[k] : const SizedBox.shrink(),
                ],
              ),
          ],
        );
      },
    );
  }
}

/// Content that scrolls sideways where it does not fit: tables, long groups.
class MsScrollX extends StatelessWidget {
  const MsScrollX({super.key, required this.child, this.controller});

  final Widget child;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) =>
      SingleChildScrollView(scrollDirection: Axis.horizontal, controller: controller, child: child);
}
