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

  // a single row: position, avatar, name, bar, hours (the bar below doubled the
  // height of every entry)
  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return Row(
      children: [
        SizedBox(
          width: g.d(20),
          child: MsText.mono('$rank', tone: MsTextTone.tertiary),
        ),
        MsAvatar(name, size: MsAvatarSize.small),
        const PixelGap(12, 0),
        // fixed column: the bars all start at the same point; a long name wraps
        // instead of being cut
        SizedBox(width: g.d(96), child: MsText(name)),
        const PixelGap(8, 0),
        Expanded(
          child: MsProgress(
            value: fraction.clamp(0, 1).toDouble(),
            thin: true,
            semanticLabel: '$name $value',
          ),
        ),
        const PixelGap(12, 0),
        MsText.mono(value),
      ],
    );
  }
}
