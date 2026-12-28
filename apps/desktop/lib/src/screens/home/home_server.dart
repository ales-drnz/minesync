// A server on the home: its slab, with what the app can do.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';
import '../common.dart';
import '../server/pc_panel.dart';
import '../start_play.dart';

/// How far the download of [state] in the background is. Null without one, and
/// before the first byte and after the last: there is nothing to show there.
double? prefetchProgress(SpaceState state) {
  final t = state.transfer;
  return t == null || !t.background || t.phase != 'download' || t.done >= t.total
      ? null
      : t.fraction;
}

class HomeServer extends StatefulWidget {
  const HomeServer({super.key, required this.space});
  final SpaceSummary space;

  @override
  State<HomeServer> createState() => _HomeServerState();
}

class _HomeServerState extends State<HomeServer> {
  @override
  void initState() {
    super.initState();
    final app = AppStateScope.read(context);
    if (app.folderOf(widget.space.id) != null) {
      app.spaceState(widget.space.id).ensureLoaded();
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final ss = app.spaceState(widget.space.id);
    return ListenableBuilder(listenable: ss, builder: (context, _) => _slab(context, app, ss));
  }

  Widget _slab(BuildContext context, AppState app, SpaceState ss) {
    final strings = context.s;
    final s = strings.home;
    final sp = widget.space;
    final l = sp.lock;
    final view = LockView.of(sp, me: app.me);
    final online = app.connection == Connection.online;
    final address = joinAddresses(sp).main;
    // the session opens only if it really runs in this window
    final here = app.session?.space == sp.id;
    final progress = prefetchProgress(ss);
    void open() => app.go(ServerRoute(sp.id));
    return ServerSlab(
      space: sp,
      me: app.me,
      image: serverIcon(app, sp),
      facts: worldFacts(strings, sp, world: worldOnPc(sp, ss)),
      note: view == LockView.mine && !here ? s.youHostElsewhere : null,
      below: progress == null ? null : MsProgress(value: progress, label: s.prefetch),
      onPressed: open,
      actions: [
        if (view == LockView.free)
          MsKey(label: strings.actions.play, onPressed: online ? () => startPlay(app, sp.id) : null)
        else if (view == LockView.mine && here)
          MsButton(
            label: s.openSession,
            icon: MsIcons.terminal,
            variant: MsButtonVariant.primary,
            onPressed: open,
          )
        else if (view.isOpen && address != null)
          MsButton(
            label: strings.actions.copyAddress,
            icon: MsIcons.copy,
            onPressed: () => copyText(context, address, done: strings.actions.copied),
          )
        // one's own session left hanging: it is resumed from here, as on the
        // server page
        else if (view == LockView.stale && l!.memberId == app.me?.id)
          MsKey(
            label: strings.server.resume,
            warm: true,
            onPressed: online && !app.uploadingHere(sp.id)
                ? () => startPlay(app, sp.id, force: true, expect: l)
                : null,
          )
        else if (view == LockView.stale)
          MsButton(label: s.whatToDo, icon: MsIcons.info, onPressed: open),
      ],
    );
  }
}
