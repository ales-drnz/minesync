// Settings: how the app starts and what closing the window does.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';

List<MsSettingRow> startupRows(BuildContext context, AppState app) {
  final t = context.s.settings;
  return [
    MsSettingRow(
      title: t.autostart,
      description: t.autostartHint,
      control: _AutostartSwitch(app: app),
    ),
    MsSettingRow(
      title: t.tray,
      description: t.trayHint,
      control: MsSwitch(
        value: app.config.prefs['tray'] as bool? ?? true,
        semanticLabel: t.tray,
        onChanged: (v) => app.setPref('tray', v),
      ),
    ),
  ];
}

/// Off until the system has said how it is.
class _AutostartSwitch extends StatefulWidget {
  const _AutostartSwitch({required this.app});
  final AppState app;

  @override
  State<_AutostartSwitch> createState() => _AutostartSwitchState();
}

class _AutostartSwitchState extends State<_AutostartSwitch> {
  late final _system = widget.app.deps.platform.autostart;
  bool? _on;

  @override
  void initState() {
    super.initState();
    unawaited(
      _system.enabled.then((v) {
        if (mounted) setState(() => _on = v);
      }),
    );
  }

  @override
  Widget build(BuildContext context) => MsSwitch(
    value: _on ?? false,
    semanticLabel: context.s.settings.autostart,
    onChanged: _on == null
        ? null
        : (v) {
            setState(() => _on = v);
            unawaited(_system.setEnabled(v));
          },
  );
}
