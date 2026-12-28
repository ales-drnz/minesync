// Administration tab of a server (admin only): its panels, in order.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../widgets/page.dart';
import '../server_data.dart';
import '../widgets/load_state.dart';
import 'danger_panel.dart';
import 'disk_panel.dart';
import 'exclusions_panel.dart';
import 'identity_panel.dart';
import 'overrides_panel.dart';

class ServerAdminTab extends StatelessWidget {
  const ServerAdminTab({super.key, required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final d = ServerDataScope.of(context);
    final det = d.details.value;
    if (det == null) return LoadState(error: d.details.error, onRetry: d.reload);
    return MsStack(
      gap: 16,
      children: [
        AutoGrid(
          minWidth: 460,
          equal: true,
          children: [
            IdentityPanel(key: ValueKey('id-${space.name}'), space: space),
            OverridesPanel(key: ValueKey(det.overrides.toString()), details: det),
            ExclusionsPanel(details: det),
            DiskPanel(space: space, details: det),
          ],
        ),
        DangerPanel(space: space, details: det),
      ],
    );
  }
}
