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
    // the number's colour tells the type: green save, blue automatic,
    // yellow restore (the title says it in words)
    final tone = switch (gen.kind) {
      GenerationKind.push => MsLevelTone.accent,
      GenerationKind.autosave => MsLevelTone.info,
      GenerationKind.restore => MsLevelTone.warn,
    };
    return MsListRow(
      // the title wraps as much as needed instead of shrinking to a few
      // letters beside «Current»
      selected: selected,
      onTap: onTap,
      // fixed column: numbers stay aligned even with #10 and beyond;
      // 72 so that "#9999" fits (at 56 "#140" became "#1...")
      lead: SizedBox(
        width: PixelScope.of(context).d(72),
        child: Align(
          alignment: Alignment.centerLeft,
          child: MsLevel('#${gen.n}', tone: tone),
        ),
      ),
      title: strings.versions.title(gen),
      // who (in their colour), when, how much and what changed: a single
      // row of labels that wraps, so the name stays on the first line
      metaChild: Wrap(
        spacing: PixelScope.of(context).d(4),
        runSpacing: PixelScope.of(context).d(4),
        children: [
          MsNameTag(gen.author),
          for (final m in [
            when ?? strings.fmt.ago(app.localTime(gen.ts), app.now()),
            strings.fmt.size(st.size),
            s.statsLabel(st.added, st.changed, st.removed),
          ])
            MsMeta([m]),
        ],
      ),
      trail: isHead ? MsPill(strings.versions.current, tone: MsStatusTone.ok) : null,
    );
  }
}
