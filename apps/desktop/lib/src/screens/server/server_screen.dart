// Overview of a server: tabs with the «More» menu (download, upload, verify,
// open folder), the state with what can be done, where the world is when it
// does not respond, the transfer in progress and what is on this PC with its
// settings (folder, Java, memory, shutdown).
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show LockView, WorldWhere;

import '../../l10n/l10n.dart';
import '../../shell/offline_notice.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';
import '../common.dart';
import 'pc_panel.dart';
import 'server_play.dart';
import 'server_tabs.dart';
import 'transfer_panel.dart';

class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key, required this.space});

  /// Id of the space.
  final String space;

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> {
  @override
  void initState() {
    super.initState();
    _loadAfterFrame();
  }

  @override
  void didUpdateWidget(ServerScreen old) {
    super.didUpdateWidget(old);
    if (old.space != widget.space) _loadAfterFrame();
  }

  /// Reads notify immediately: never during build (the Home cards also
  /// listen to the same server).
  void _loadAfterFrame() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _load();
  });

  void _load() {
    final app = AppStateScope.read(context);
    final ss = app.spaceState(widget.space)..ensureLoaded();
    // hub session settings (automatic shutdown)
    unawaited(app.loadDetails(widget.space));
    // Java is also searched before a folder is linked: otherwise
    // «On your PC» would stay stuck on «Searching for Java on this PC…»
    if (app.space(widget.space)?.profile == Profile.minecraft) {
      unawaited(ss.ensureJava());
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final sp = app.space(widget.space);
    if (sp == null) return _Gone(id: widget.space);
    final ss = app.spaceState(sp.id);
    return ListenableBuilder(
      listenable: ss,
      builder: (context, _) {
        _maybeLoadHistory(app, sp, ss);
        return ScreenBody(
          children: [
            if (app.connection == Connection.offline) const HubOffline(),
            ServerTabs(
              space: sp.id,
              current: ServerTab.overview,
              more: _More(space: sp, state: ss),
            ),
            // the times go on by themselves
            Ticking(
              builder: (_) => ServerPlay(space: sp, state: ss),
            ),
            if (sp.head != null && (sp.lock?.stale ?? false) && sp.lock!.memberId != app.me?.id)
              WorldWhere(space: sp, canForce: true),
            if (_visible(ss.outcome)) OutcomeAlert(state: ss),
            if (ss.transfer != null) TransferPanel(space: sp, state: ss),
            PcPanel(space: sp, state: ss),
          ],
        );
      },
    );
  }

  /// Re-reads the history when the head changes (after a save).
  void _maybeLoadHistory(AppState app, SpaceSummary sp, SpaceState ss) {
    final head = sp.head?.n;
    if (head == null || ss.historyLoading || ss.historyError != null) return;
    if (ss.history.isNotEmpty && ss.history.first.n == head) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ss.loadHistory());
    });
  }

  static bool _visible(SpaceOutcome? o) => switch (o) {
    null => false,
    PullDone(:final background) => !background,
    OpFailed(:final background, :final error) =>
      !background && !(error is SyncException && error.kind == SyncErrorKind.cancelled),
    _ => true,
  };
}

class _Gone extends StatelessWidget {
  const _Gone({required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s;
    final t = s.sync.errSpaceGone;
    return ScreenBody(
      children: [
        MsEmptyState(
          title: t[0].toUpperCase() + t.substring(1),
          icon: MsIcons.warn,
          action: MsButton(
            label: s.shell.home,
            icon: MsIcons.home,
            onPressed: () => app.go(const HomeRoute()),
          ),
        ),
      ],
    );
  }
}

/// What is done rarely.
class _More extends StatelessWidget {
  const _More({required this.space, required this.state});
  final SpaceSummary space;
  final SpaceState state;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.server;
    final view = LockView.of(space, me: app.me);
    final online = app.connection == Connection.online;
    final canSync = state.linked && !state.busy && online;
    final others = space.lock != null && space.lock!.memberId != app.me?.id;
    return MsMenu(
      label: s.more,
      items: [
        MsMenuItem(label: s.pull, icon: MsIcons.download, onSelected: canSync ? state.pull : null),
        MsMenuItem(
          label: s.push,
          icon: MsIcons.upload,
          onSelected: canSync && view == LockView.free ? state.push : null,
        ),
        MsMenuItem(
          label: s.verify,
          icon: MsIcons.shield,
          onSelected: canSync ? state.verify : null,
        ),
        MsMenuItem(
          label: s.openFolder,
          icon: MsIcons.folder,
          onSelected: state.folder != null ? state.openFolder : null,
        ),
        if (others && view != LockView.stale && (app.me?.admin ?? false))
          MsMenuItem(
            label: '${context.s.takeover.forcePlay}…',
            icon: MsIcons.unlock,
            onSelected: online ? () => forcePlay(context, space) : null,
          ),
      ],
    );
  }
}
