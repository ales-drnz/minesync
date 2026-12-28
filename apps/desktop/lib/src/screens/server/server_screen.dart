// Overview of a server: header with modpack and «More» menu (download,
// upload, verify, open folder), the «Play» panel depending on who holds the
// lock (free, someone else, stale, me), how to join (pack for players,
// address), what is on this PC with its settings (folder, Java, memory,
// shutdown) and the transfer in progress.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../dialogs/force_dialog.dart';
import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';
import '../common.dart';
import 'pc_panel.dart';
import 'play_panels.dart';
import 'server_tabs.dart';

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
        final online = app.connection == Connection.online;
        final view = lockViewOf(sp, app.me);
        return ScreenBody(
          children: [
            ServerTabs(space: sp.id, current: ServerTab.overview),
            _Header(space: sp, state: ss, view: view),
            switch (view) {
              LockView.free => FreePanel(space: sp, state: ss, online: online),
              LockView.play => OtherPanel(space: sp),
              LockView.saving => SavingPanel(space: sp),
              LockView.stale => StalePanel(space: sp),
              LockView.mine => MinePanel(space: sp),
            },
            if (view == LockView.stale && sp.head != null && sp.lock?.memberId != app.me?.id)
              WorldWhere(space: sp),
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
        MsPanel(
          child: MsEmptyState(
            title: t[0].toUpperCase() + t.substring(1),
            art: const MsArt(MsArts.crackedBlock),
            error: true,
            action: MsButton(
              label: s.shell.home,
              icon: const MsIcon(MsIcons.home),
              onPressed: () => app.go(const HomeRoute()),
            ),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.space, required this.state, required this.view});
  final SpaceSummary space;
  final SpaceState state;
  final LockView view;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.server;
    final g = PixelScope.of(context);
    final l = state.layout;
    // the copy on this PC if there is one, otherwise what the hub knows of HEAD
    final w = space.world;
    final loader = l?.loader ?? w?.loader?.name;
    final loaderVersion = l?.loader != null ? l?.loaderVersion : w?.loaderVersion;
    final mcVersion = l?.mcVersion ?? w?.mcVersion;
    final mods = l != null && state.scan.exists ? state.scan.mods : (w?.mods ?? 0);
    final canSync = state.linked && !state.busy && app.connection == Connection.online;
    return Row(
      children: [
        // 64 like the server icon in the web hub, 16 from the text
        ServerTile(id: space.id, size: 64, iconUrl: serverIconUrl(app, space.id, space.head?.n)),
        SizedBox(width: g.d(16)),
        Expanded(
          child: MsStack(
            gap: 8,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MsText.h2(space.name),
              // same order as the web hub: Minecraft, loader, mods
              MsRow(
                gap: 8,
                children: [
                  if (space.profile == Profile.generic) MsChip(context.s.world.genericFolder),
                  if (mcVersion != null) MsChip(context.s.world.minecraft(mcVersion)),
                  if (loader != null && loader != 'vanilla')
                    MsChip(context.s.world.loader(loader, loaderVersion)),
                  if (mods > 0)
                    MsChip(context.s.world.mods(mods), icon: const MsIcon(MsIcons.mods)),
                ],
              ),
            ],
          ),
        ),
        SizedBox(width: g.d(16)),
        MsMenuButton(
          label: s.more,
          items: [
            MsMenuItem(
              label: s.pull,
              icon: const MsIcon(MsIcons.download),
              onSelected: canSync ? state.pull : null,
            ),
            MsMenuItem(
              label: s.push,
              icon: const MsIcon(MsIcons.upload),
              onSelected: canSync && view == LockView.free ? state.push : null,
            ),
            MsMenuItem(
              label: s.verify,
              icon: const MsIcon(MsIcons.shield),
              onSelected: canSync ? state.verify : null,
            ),
            MsMenuItem(
              label: s.openFolder,
              icon: const MsIcon(MsIcons.folder),
              onSelected: state.folder != null ? state.openFolder : null,
            ),
            if ((view == LockView.play || view == LockView.saving) && (app.me?.admin ?? false))
              MsMenuItem(
                label: s.forceAdmin,
                icon: const MsIcon(MsIcons.unlock),
                onSelected: () => showForceDialog(context, space.id),
              ),
          ],
        ),
      ],
    );
  }
}
