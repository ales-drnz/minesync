// Coloured counts of added, changed and removed files.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';

/// Colored "+2 ~31 −0", with the sentence for screen readers.
class ChangeCounts extends StatelessWidget {
  const ChangeCounts({super.key, required this.stats});
  final GenerationStats stats;

  @override
  Widget build(BuildContext context) {
    final s = context.s.server;
    return Semantics(
      label: s.changesLabel(stats.added, stats.changed, stats.removed),
      excludeSemantics: true,
      child: MsRow(
        gap: 8,
        wrap: false,
        children: [
          MsText.mono('+${stats.added}', tone: MsTextTone.ok),
          MsText.mono('~${stats.changed}', tone: MsTextTone.warn),
          MsText.mono('−${stats.removed}', tone: MsTextTone.err),
        ],
      ),
    );
  }
}
