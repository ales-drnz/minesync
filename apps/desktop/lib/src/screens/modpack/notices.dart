// Notices of the Mods tab: no folder, someone is playing, Modrinth down.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';

/// The server is not on this PC: «Download the server» instead of the mods.
class NoFolder extends StatelessWidget {
  const NoFolder({super.key, required this.space, required this.mp});
  final SpaceSummary space;
  final ModpackController mp;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final ss = AppStateScope.of(context).spaceState(space.id);
    return ListenableBuilder(
      listenable: ss,
      builder: (context, _) => MsEmptyState(
        icon: MsIcons.folder,
        title: s.noFolder,
        action: MsButton(
          label: s.getServer,
          variant: MsButtonVariant.primary,
          icon: MsIcons.download,
          loading: ss.busy,
          onPressed: ss.busy
              ? null
              : () async {
                  await ss.linkTo(ss.suggestedFolder);
                  await ss.pull();
                  await mp.load(force: true);
                },
        ),
      ),
    );
  }
}

class LockedAlert extends StatelessWidget {
  const LockedAlert({super.key, required this.space, required this.mp});
  final SpaceSummary space;
  final ModpackController mp;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final app = AppStateScope.of(context);
    final on = app.notifyWhenFree(space.id);
    final uploading = space.lock?.info.action == 'push';
    return MsAlert(
      title: s.lockedTitle(mp.holder ?? '', uploading: uploading),
      text: s.lockedText(uploading: uploading),
      icon: MsIcons.lock,
      tone: MsTone.play,
      actions: [
        MsButton(
          label: on ? s.notifyFreeOn : s.notifyFree,
          icon: MsIcons.bell,
          // with changes ready the main button is the one that applies them
          variant: mp.dirty ? MsButtonVariant.tonal : MsButtonVariant.primary,
          onPressed: on ? null : () => app.setNotifyWhenFree(space.id, true),
        ),
      ],
    );
  }
}

class ModrinthDownAlert extends StatelessWidget {
  const ModrinthDownAlert({super.key, required this.mp});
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
      tone: MsTone.stale,
      actions: [
        MsButton(
          label: context.s.actions.retry,
          icon: MsIcons.refresh,
          onPressed: mp.retryModrinth,
        ),
      ],
    );
  }
}
