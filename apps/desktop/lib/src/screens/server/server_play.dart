// The top of the page of a server: its state and what can be done now.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';
import '../common.dart';
import '../errors.dart';
import '../start_play.dart';
import 'pc_panel.dart';

/// Takes [space] from its holder after two confirmations, and plays.
Future<void> forcePlay(BuildContext context, SpaceSummary space) async {
  final app = AppStateScope.read(context);
  final strings = context.s;
  final l = space.lock;
  if (!await confirmForcePlay(context, space)) return;
  try {
    await startPlay(app, space.id, force: true, expect: l);
  } on Object catch (e) {
    if (context.mounted) {
      toast(context, strings.server.forceFailed, detail: errorText(strings, e), error: true);
    }
  }
}

class ServerPlay extends StatelessWidget {
  const ServerPlay({super.key, required this.space, required this.state});
  final SpaceSummary space;
  final SpaceState state;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final view = LockView.of(space, me: app.me);
    final own = space.lock != null && space.lock!.memberId == app.me?.id;
    final hung = view == LockView.stale && own;
    final s = context.s.server;
    String ago(int ms) => context.s.fmt.ago(app.localTime(ms), app.now());
    return ServerHero(
      space: space,
      me: app.me,
      image: serverIcon(app, space),
      facts: worldFacts(context.s, space, loaderVersion: true, world: worldOnPc(space, state)),
      title: view == LockView.mine ? s.mineTitle : null,
      text: switch (view) {
        LockView.free => s.freeText,
        LockView.mine => s.mineText,
        _ => hung ? s.staleMineText : null,
      },
      note: view == LockView.free
          ? _toDownload(context.s, ago)
          : hung && space.lock!.lastBeat > 0
          ? s.lastSignal(ago(space.lock!.lastBeat))
          : null,
      actions: _actions(context, app, view, own: own),
    );
  }

  /// The last save and what Play has to wait for; null when nothing.
  String? _toDownload(AppStrings s, String Function(int ms) ago) {
    final head = space.head;
    if (head == null) return null;
    final wait = !state.linked
        ? s.server.firstDownload(s.fmt.size(head.stats.size))
        : state.pending != null
        ? s.server.toDownload(state.pending!.files)
        : null;
    return wait == null ? null : '${s.lock.lastSave(head.author, ago(head.ts))}. $wait.';
  }

  List<Widget> _actions(BuildContext context, AppState app, LockView view, {required bool own}) {
    final strings = context.s;
    final s = strings.server;
    final online = app.connection == Connection.online;
    final address = view.isOpen ? joinAddresses(space).main : null;
    final notice = app.notifyWhenFree(space.id);
    final notify = MsButton(
      label: notice ? s.notifyOn : s.notifyMe,
      icon: notice ? MsIcons.check : MsIcons.bell,
      variant: notice || view == LockView.stale ? MsButtonVariant.tonal : MsButtonVariant.primary,
      onPressed: () => app.setNotifyWhenFree(space.id, !notice),
    );
    return [
      if (address != null)
        MsButton(
          label: strings.actions.copyAddress,
          icon: MsIcons.copy,
          onPressed: () => copyText(context, address, done: strings.actions.copied),
        ),
      ...switch (view) {
        LockView.free => [
          MsKey(
            label: strings.actions.play,
            large: true,
            onPressed: online ? () => startPlay(app, space.id) : null,
          ),
        ],
        // nothing to wait for or to take over from oneself
        LockView.mine => const [],
        LockView.uploading when own => const [],
        LockView.playing || LockView.uploading => [notify],
        // one's own session left hanging (MineSync closed while hosting): it
        // resumes without the confirmations for taking someone else's
        LockView.stale when own => [
          MsKey(
            label: s.resume,
            large: true,
            warm: true,
            onPressed: online && !app.uploadingHere(space.id)
                ? () => startPlay(app, space.id, force: true, expect: space.lock)
                : null,
          ),
        ],
        LockView.stale => [
          if (notice)
            notify
          else
            MsButton(
              label: s.wait(space.lock!.name),
              icon: MsIcons.clock,
              onPressed: () async {
                await app.setNotifyWhenFree(space.id, true);
                if (context.mounted) toast(context, s.willNotify);
              },
            ),
          MsButton(
            label: '${strings.takeover.forcePlay}…',
            icon: MsIcons.unlock,
            variant: MsButtonVariant.primary,
            onPressed: online ? () => forcePlay(context, space) : null,
          ),
        ],
      },
    ];
  }
}
