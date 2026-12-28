// Row of a ranking: name, bar and value.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

/// A ranking row (also used by Players).
class RankRow extends StatelessWidget {
  const RankRow({
    super.key,
    required this.rank,
    required this.name,
    required this.value,
    required this.fraction,
  });

  final int rank;
  final String name;
  final String value;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return Row(
      spacing: g.d(12),
      children: [
        SizedBox(
          width: g.d(12),
          child: MsText('$rank', role: MsTextRole.mono, tone: MsTextTone.secondary),
        ),
        MsAvatar(name, cell: 4, decorative: true),
        // fixed column: the bars all start at the same point; a long name wraps
        // instead of being cut
        SizedBox(width: g.d(96), child: MsText(name)),
        Expanded(
          child: MsProgress(
            value: fraction.clamp(0, 1).toDouble(),
            flat: true,
            semanticLabel: '$name $value',
          ),
        ),
        MsText(value, role: MsTextRole.mono),
      ],
    );
  }
}
