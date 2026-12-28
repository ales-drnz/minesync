// Settings: the hub this PC is connected to.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';

List<MsSettingRow> hubRows(BuildContext context, AppState app) {
  final t = context.s.settings;
  final me = app.me;
  final hub = app.config.hub;
  final address = hub == null ? null : (Uri.tryParse(hub)?.authority ?? hub);
  return [
    MsSettingRow(
      title: t.hubConnection,
      description: me != null
          ? t.hubHint(address, me.name, me.admin)
          : address != null
          ? t.notConnectedTo(address)
          : t.notConnected,
      control: MsButton(
        label: t.changeHub,
        onPressed: app.hosting ? null : () => app.go(const FirstRunRoute()),
      ),
    ),
  ];
}
