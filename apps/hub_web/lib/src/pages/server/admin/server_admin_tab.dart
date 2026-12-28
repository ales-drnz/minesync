// Admin tab of a server (admins only): its panels, in order.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../server_data.dart';
import '../widgets/load_state.dart';
import '../widgets/tab_head.dart';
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
    return MsStack(
      gap: 24,
      children: [
        TabHead(space: space, title: context.s.server.tabAdmin),
        if (det == null)
          LoadState(error: d.details.error, onRetry: d.reload)
        else
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: PixelScope.of(context).d(MsWidths.form)),
              child: MsStack(
                gap: 32,
                children: [
                  IdentityPanel(key: ValueKey('id-${space.name}'), space: space),
                  OverridesPanel(key: ValueKey(det.overrides.toString()), details: det),
                  ExclusionsPanel(details: det),
                  DiskPanel(space: space, details: det),
                  DangerPanel(space: space, details: det),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
