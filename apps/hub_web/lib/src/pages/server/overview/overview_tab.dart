// Overview tab of a server: its panels, in order.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../widgets/page.dart';
import '../../../widgets/ticking.dart';
import 'lock_panel.dart';
import 'recent_panel.dart';
import 'space_panel.dart';
import 'stats_panel.dart';
import 'world_panel.dart';

class ServerOverviewTab extends StatelessWidget {
  const ServerOverviewTab({super.key, required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final minecraft = space.profile == Profile.minecraft;
    return MsStack(
      gap: 16,
      children: [
        Ticking(builder: (context) => LockPanel(space: space)),
        if (minecraft)
          const AutoGrid(minWidth: 380, equal: true, children: [WorldPanel(), PropertiesPanel()]),
        const StatsPanel(),
        AutoGrid(
          minWidth: 380,
          equal: true,
          children: [
            RecentPanel(space: space),
            SpacePanel(space: space),
          ],
        ),
      ],
    );
  }
}

/// Short phrases in a single sentence: «Always the last 10 versions, all those
/// of the last 24 hours.».
String sentence(List<String> parts) {
  final t = parts.join(', ');
  return t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}.';
}
