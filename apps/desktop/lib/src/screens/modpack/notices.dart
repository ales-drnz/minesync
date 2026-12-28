// Notices of the Mods tab: no folder, someone is playing, Modrinth down.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';

/// The server is not on this PC: a single notice with «Download the server».
class NoFolderAlert extends StatelessWidget {
  const NoFolderAlert({super.key, required this.space, required this.mp});
  final SpaceSummary space;
  final ModpackController mp;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final app = AppStateScope.of(context);
    return MsAlert(
      title: s.noFolder,
      tone: MsAlertTone.info,
      actions: [
        MsButton(
          label: s.getServer,
          variant: MsButtonVariant.primary,
          icon: const MsIcon(MsIcons.download),
          onPressed: () async {
            final ss = app.spaceState(space.id);
            await ss.linkTo(ss.suggestedFolder);
            await ss.pull();
            await mp.load(force: true);
          },
        ),
      ],
    );
  }
}

class LockedAlert extends StatelessWidget {
  const LockedAlert({required this.space, required this.mp});
  final SpaceSummary space;
  final ModpackController mp;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final app = AppStateScope.of(context);
    final on = app.notifyWhenFree(space.id);
    final l = space.lock;
    final saving = l != null && isSaving(l);
    return MsAlert(
      title: s.lockedTitle(mp.holder ?? '', saving: saving),
      text: s.lockedText(saving: saving),
      icon: const MsIcon(MsIcons.lock),
      tone: MsAlertTone.warn,
      actions: [
        MsButton(
          label: on ? s.notifyFreeOn : s.notifyFree,
          size: MsButtonSize.sm,
          icon: const MsIcon(MsIcons.bell),
          onPressed: on ? null : () => app.setNotifyWhenFree(space.id, true),
        ),
      ],
    );
  }
}

class ModrinthDownAlert extends StatelessWidget {
  const ModrinthDownAlert({required this.mp});
  final ModpackController mp;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final at = mp.lastAttempt;
    return MsAlert(
      title: s.modrinthDown,
      text: [
        s.modrinthDownText,
        if (at != null) s.modrinthNext(context.s.fmt.clock(at), mp.env.retryEvery.inSeconds),
      ].join(' '),
      tone: MsAlertTone.warn,
      actions: [
        MsButton(
          label: context.s.actions.retry,
          size: MsButtonSize.sm,
          icon: const MsIcon(MsIcons.refresh),
          onPressed: mp.retryModrinth,
        ),
      ],
    );
  }
}
