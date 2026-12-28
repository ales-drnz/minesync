// Settings: the notifications on the desktop.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';

List<MsSettingRow> notificationRows(BuildContext context, AppState app) {
  final t = context.s.settings;
  return [
    MsSettingRow(
      title: t.quietInGame,
      description: t.quietInGameHint,
      control: MsSwitch(
        value: app.quietInGame,
        semanticLabel: t.quietInGame,
        onChanged: (v) => app.setPref('notify.quietInGame', v ? true : null),
      ),
    ),
    for (final (key, title, hint) in [
      ('friendOpens', t.notifyFriendOpens, t.notifyFriendOpensHint),
      ('serverFree', t.notifyServerFree, t.notifyServerFreeHint),
      ('sessionProblems', t.notifySessionProblems, t.notifySessionProblemsHint),
      ('everySave', t.notifyEverySave, t.notifyEverySaveHint),
      ('update', t.notifyUpdate, t.notifyUpdateHint),
    ])
      MsSettingRow(
        title: title,
        description: hint,
        control: MsSwitch(
          value: app.notifyPref(key),
          semanticLabel: title,
          onChanged: (v) => app.setPref('notify.$key', v),
        ),
      ),
  ];
}
