// Overview tab of a server: its state with what can be done, how to join and
// who is on it, then world, server, statistics and the latest versions.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import 'recent_panel.dart';
import 'session_panel.dart';
import 'stats_panel.dart';
import 'world_panel.dart';

class ServerOverviewTab extends StatelessWidget {
  const ServerOverviewTab({super.key, required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final v = context.s.server;
    return MsStack(
      gap: 24,
      children: [
        Ticking(builder: (context) => SessionPanel(space: space)),
        if (space.head == null) ...[
          MsEmptyState(icon: MsIcons.save, title: v.emptyTitle, text: v.noSaveYet),
          const StatsPanel(),
        ] else ...[
          if (space.profile == Profile.minecraft)
            const MsColumns(children: [(1, WorldPanel()), (1, PropertiesPanel())]),
          MsColumns(
            children: [
              const (1, StatsPanel()),
              (1, RecentPanel(space: space)),
            ],
          ),
        ],
      ],
    );
  }
}
