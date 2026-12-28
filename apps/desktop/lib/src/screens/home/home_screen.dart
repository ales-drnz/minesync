// Home: notices (offline, hub disk, update), the servers as cards with the
// lock state and the live activity. «New server» is in the sidebar. With no
// servers: empty state with «Create the first server» for admins.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../dialogs/gc_dialog.dart';
import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import 'activity_panel.dart';
import 'server_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(AppStateScope.read(context).probePc());
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.home;
    final empty = app.spaces.isEmpty && app.connection == Connection.online;
    final alerts = [
      if (app.connection == Connection.offline) const _OfflineAlert(),
      if (_hubNearlyFull(app.hub?.disk) && !empty) const _HubFullAlert(),
      if (app.deps.platform.updates.ready != null && !app.updateDismissed) const _UpdateAlert(),
    ];
    if (empty) {
      return ScreenBody(
        children: [
          ...alerts,
          const _EmptyHome(),
          Center(child: MsLive(s.connectedTo(app.hub?.name ?? '', app.latencyMs ?? 0))),
        ],
      );
    }
    return Focus(
      autofocus: true,
      child: ScreenBody(
        children: [
          ...alerts,
          // the title sits with its content (12), closer than the page
          // containers are to each other (16)
          MsStack(
            gap: 12,
            children: [
              MsText.h2(s.question),
              // servers on the left and activity on the right when there is
              // room: the log has short rows, at full width it would leave half
              // empty
              Columns(
                minWidth: 460,
                equal: false,
                children: [
                  (
                    2,
                    AutoGrid(
                      minWidth: 360,
                      children: [
                        for (final sp in app.spaces) ServerCard(key: ValueKey(sp.id), space: sp),
                      ],
                    ),
                  ),
                  (3, const ActivityPanel()),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The hub's disk is almost full: less than 5% or less than twice the
/// threshold below which the hub refuses saves.
bool _hubNearlyFull(DiskInfo? d) =>
    d != null && d.total > 0 && (d.free < d.total ~/ 20 || d.free < d.minFree * 2);

class _OfflineAlert extends StatelessWidget {
  const _OfflineAlert();

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.home;
    return MsAlert(
      tone: MsAlertTone.warn,
      title: s.offlineTitle,
      text: s.offlineText(app.deps.retryEvery.inSeconds),
      actions: [
        MsButton(
          label: context.s.actions.retry,
          size: MsButtonSize.sm,
          icon: const MsIcon(MsIcons.refresh),
          onPressed: app.retry,
        ),
      ],
    );
  }
}

class _HubFullAlert extends StatelessWidget {
  const _HubFullAlert();

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s;
    final d = app.hub!.disk;
    return MsAlert(
      tone: MsAlertTone.err,
      title: s.home.hubFullTitle(s.fmt.size(d.free), s.fmt.size(d.total)),
      text: s.home.hubFullText,
      // only an admin does the cleanup; the others just read the text
      actions: [
        if (app.me?.admin ?? false)
          MsButton(
            label: s.home.cleanup,
            size: MsButtonSize.sm,
            icon: const MsIcon(MsIcons.trash),
            onPressed: app.connection == Connection.online ? () => showGcDialog(context) : null,
          ),
      ],
    );
  }
}

class _UpdateAlert extends StatelessWidget {
  const _UpdateAlert();

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.home;
    final updates = app.deps.platform.updates;
    return MsAlert(
      tone: MsAlertTone.ok,
      title: s.updateTitle(updates.ready!),
      text: s.updateText,
      actions: [
        MsButton(
          label: s.later,
          variant: MsButtonVariant.ghost,
          size: MsButtonSize.sm,
          onPressed: app.dismissUpdate,
        ),
        MsButton(
          label: s.restartNow,
          variant: MsButtonVariant.primary,
          size: MsButtonSize.sm,
          // never while hosting a server: the chip in the bar remains
          onPressed: app.hosting ? null : updates.restart,
        ),
      ],
    );
  }
}

class _EmptyHome extends StatelessWidget {
  const _EmptyHome();

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.home;
    final admin = app.me?.admin ?? false;
    // the margins are given by MsEmptyState
    return MsPanel(
      child: MsStack(
        gap: 16,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          MsEmptyState(
            title: s.emptyTitle,
            text: s.emptyText,
            art: const MsArt(MsArts.emptyIsland),
            action: admin
                ? MsButton(
                    label: s.createFirst,
                    variant: MsButtonVariant.primary,
                    size: MsButtonSize.lg,
                    icon: const MsIcon(MsIcons.plus),
                    onPressed: () => AppStateScope.read(context).go(const NewServerRoute()),
                  )
                : null,
          ),
          MsText.small(s.notAdminHint, tone: MsTextTone.secondary, align: TextAlign.center),
        ],
      ),
    );
  }
}
