// A version of the world in a list.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';

/// Row of a version: number, title, author and when, counts.
class GenerationRow extends StatelessWidget {
  const GenerationRow({
    super.key,
    required this.gen,
    required this.isHead,
    this.when,
    this.selected = false,
    this.onTap,
  });

  final GenerationSummary gen;
  final bool isHead;

  /// When, already formatted (by default "N min ago").
  final String? when;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final st = gen.stats;
    return MsListRow(
      selected: selected,
      onPressed: onTap,
      // fixed column: numbers stay aligned even with #10 and beyond
      leading: ConstrainedBox(
        constraints: BoxConstraints(minWidth: PixelScope.of(context).d(64)),
        child: MsText('#${gen.n}', role: MsTextRole.titleM),
      ),
      title: strings.versions.title(gen),
      meta: [
        gen.author,
        when ?? strings.fmt.ago(app.localTime(gen.ts), app.now()),
        strings.fmt.size(st.size),
        s.statsLabel(st.added, st.changed, st.removed),
      ],
      trailing: isHead ? MsChip(strings.versions.current, tone: MsChipTone.good) : null,
    );
  }
}
