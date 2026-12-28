// The latest versions.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show VersionRow;

import '../../../l10n/l10n.dart';
import '../../../router.dart';
import '../../../state/hub_state.dart';
import '../../../state/retry_when_online.dart';
import '../widgets/load_state.dart';

class RecentPanel extends StatefulWidget {
  const RecentPanel({super.key, required this.space});
  final SpaceSummary space;

  @override
  State<RecentPanel> createState() => _RecentPanelState();
}

class _RecentPanelState extends State<RecentPanel> with RetryWhenOnline {
  late Future<List<GenerationSummary>> _gens;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _gens = watched(HubStateScope.read(context).api.generations(widget.space.id, limit: 4));
  }

  @override
  void retryFailed() => _load();

  @override
  void didUpdateWidget(RecentPanel old) {
    super.didUpdateWidget(old);
    if (old.space.headDigest != widget.space.headDigest) setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    final v = context.s.server;
    void open() => context.go(HubRoutes.server(widget.space.id, ServerTab.history));
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(
          v.recentTitle,
          trailing: MsButton(label: v.allHistory, size: MsButtonSize.small, onPressed: open),
        ),
        FutureBuilder<List<GenerationSummary>>(
          future: _gens,
          builder: (context, snap) {
            if (!snap.hasData) {
              return LoadState(error: snap.error, onRetry: () => setState(_load));
            }
            if (snap.data!.isEmpty) return MsText(v.history.emptyTitle, tone: MsTextTone.secondary);
            return MsList(
              semanticLabel: v.recentLabel,
              children: [
                for (final g in snap.data!)
                  VersionRow(g, current: g.n == widget.space.headN, onPressed: open),
              ],
            );
          },
        ),
      ],
    );
  }
}
