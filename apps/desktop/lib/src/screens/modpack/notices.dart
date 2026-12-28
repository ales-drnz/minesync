// Notices of the Mods tab: no folder, someone is playing, Modrinth down.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show LockView;

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';

/// What there is while the mods of [space] cannot be shown; null when they can.
Widget? packNotice(BuildContext context, SpaceSummary space, ModpackController mp) {
  final s = context.s.modpack;
  return switch (mp.phase) {
    PackPhase.noFolder => NoFolder(space: space, mp: mp),
    PackPhase.idle || PackPhase.loading => LoadingNote(s.loading),
    PackPhase.recognizing => MsStack(
      gap: 8,
      children: [
        LoadingNote(s.recognizing),
        MsText(s.recognizingText, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
      ],
    ),
    PackPhase.noVersion => MsAlert(title: s.noVersion, text: s.noVersionText, tone: MsTone.stale),
    PackPhase.error when mp.modrinthDown => ModrinthDownAlert(mp: mp),
    PackPhase.error => MsAlert(
      title: s.loadError,
      text: '${mp.loadError ?? ''}',
      tone: MsTone.error,
      actions: [MsButton(label: context.s.actions.retry, onPressed: () => mp.load(force: true))],
    ),
    PackPhase.ready => null,
  };
}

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
    final who = LockView.holderOf(space, app.me);
    return MsAlert(
      title: s.lockedTitle(who, uploading: uploading),
      text: s.lockedText(uploading: uploading),
      icon: MsIcons.lock,
      tone: MsTone.play,
      actions: [
        // nothing to be told about one's own game or upload
        if (who != null)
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
