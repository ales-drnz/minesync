// The latest saves.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../router.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/generation.dart';
import '../widgets/change_counts.dart';
import '../widgets/load_state.dart';

class RecentPanel extends StatefulWidget {
  const RecentPanel({required this.space});
  final SpaceSummary space;

  @override
  State<RecentPanel> createState() => _RecentPanelState();
}

class _RecentPanelState extends State<RecentPanel> {
  late Future<List<GenerationSummary>> _gens;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _gens = HubStateScope.read(context).api.generations(widget.space.id, limit: 3);
  }

  @override
  void didUpdateWidget(RecentPanel old) {
    super.didUpdateWidget(old);
    if (old.space.headDigest != widget.space.headDigest) setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final v = s.server;
    final h = v.history;
    void open() => context.go(HubRoutes.server(widget.space.id, ServerTab.history));
    return MsPanel(
      title: v.recentTitle,
      foot: [
        MsButton(
          label: v.allHistory,
          size: MsButtonSize.sm,
          variant: MsButtonVariant.ghost,
          icon: const MsIcon(MsIcons.history),
          onPressed: open,
        ),
      ],
      child: FutureBuilder<List<GenerationSummary>>(
        future: _gens,
        builder: (context, snap) {
          if (!snap.hasData) {
            return LoadState(error: snap.error, onRetry: () => setState(_load));
          }
          final gens = snap.data!;
          if (gens.isEmpty) return MsText.small(h.emptyTitle, tone: MsTextTone.secondary);
          final now = app.now();
          return MsList(
            semanticLabel: v.recentLabel,
            children: [
              for (final g in gens)
                MsListRow(
                  lead: GenLevel(text: s.fmt.gen(g.n), kind: g.kind),
                  title: s.versions.title(g),
                  metaChild: GenMeta(
                    author: g.author,
                    items: [s.fmt.when(app.localTime(g.ts), now), s.fmt.size(g.stats.size)],
                  ),
                  trail: ChangeCounts(stats: g.stats),
                  onTap: open,
                ),
            ],
          );
        },
      ),
    );
  }
}
