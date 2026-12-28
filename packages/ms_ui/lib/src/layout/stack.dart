// Children one below the other or one after the other.
import 'package:flutter/widgets.dart';

import '../shape/pixel_grid.dart';

/// Children one below the other, [gap] dp apart, as wide as the space.
class MsStack extends StatelessWidget {
  const MsStack({
    super.key,
    required this.children,
    this.gap = 16,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
  });

  final List<Widget> children;

  /// In dp.
  final double gap;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: crossAxisAlignment,
    spacing: PixelScope.of(context).d(gap),
    children: children,
  );
}

/// Children one after the other, [gap] dp apart, that go to a new line when
/// they do not fit: chips, buttons.
class MsWrap extends StatelessWidget {
  const MsWrap({super.key, required this.children, this.gap = 8, this.end = false});

  final List<Widget> children;

  /// In dp.
  final double gap;

  /// Against the right edge.
  final bool end;

  @override
  Widget build(BuildContext context) {
    final d = PixelScope.of(context).d(gap);
    return Wrap(
      spacing: d,
      runSpacing: d,
      alignment: end ? WrapAlignment.end : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }
}
