// The tabs of a server: overview, mods and history.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';

enum ServerTab { overview, mods, history }

class ServerTabs extends StatelessWidget {
  const ServerTabs({super.key, required this.space, required this.current, this.more});

  final String space;
  final ServerTab current;

  /// At the right: the other actions of the page.
  final Widget? more;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.server;
    final sp = app.space(space);
    final head = sp?.head?.n;
    final tabs = MsTabs<ServerTab>(
      semanticLabel: s.tabsLabel,
      value: current,
      tabs: [
        MsTab(value: ServerTab.overview, label: s.tabOverview),
        if (sp?.profile != Profile.generic)
          MsTab(
            value: ServerTab.mods,
            label: context.s.modpack.tab,
            count: (sp?.world?.mods ?? 0) > 0 ? '${sp!.world!.mods}' : null,
          ),
        MsTab(value: ServerTab.history, label: s.tabHistory, count: head?.toString()),
      ],
      onChanged: (t) => app.go(switch (t) {
        ServerTab.overview => ServerRoute(space),
        ServerTab.mods => ModpackRoute(space),
        ServerTab.history => HistoryRoute(space),
      }),
    );
    return Row(
      spacing: PixelScope.of(context).d(8),
      children: [
        Expanded(
          child: Align(alignment: AlignmentDirectional.centerStart, child: tabs),
        ),
        ?more,
      ],
    );
  }
}
