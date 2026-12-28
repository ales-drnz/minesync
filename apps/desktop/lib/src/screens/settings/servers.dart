// Settings: folder and memory of the new servers.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';

List<MsSettingRow> serverRows(BuildContext context, AppState app) {
  final t = context.s.settings;
  final memory = app.defaultMemoryGb;
  return [
    MsSettingRow(
      title: t.worldsDir,
      description: t.worldsDirHint,
      control: _WorldsField(app: app),
    ),
    MsSettingRow(
      title: t.defaultMemory,
      description: t.defaultMemoryHint,
      value: t.gb(memory),
      control: SizedBox(
        width: PixelScope.of(context).d(200),
        child: MsSlider(
          value: memory.toDouble(),
          min: 2,
          max: 16,
          step: 1,
          semanticLabel: t.defaultMemory,
          semanticFormatter: (v) => t.gb(v.round()),
          onChanged: (v) => app.setPref('defaultMemoryGb', v.round()),
        ),
      ),
    ),
  ];
}

class _WorldsField extends StatefulWidget {
  const _WorldsField({required this.app});
  final AppState app;

  @override
  State<_WorldsField> createState() => _WorldsFieldState();
}

class _WorldsFieldState extends State<_WorldsField> {
  late final _path = TextEditingController(text: widget.app.displayPath(widget.app.worldsDir));

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MsTextInput(
    key: const ValueKey('settings-worlds'),
    controller: _path,
    semanticLabel: context.s.settings.worldsDir,
    mono: true,
    onChanged: widget.app.setWorldsDir,
  );
}
