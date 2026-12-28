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
          MsConnection(label: s.connectedTo(app.hub?.name ?? '', app.latencyMs ?? 0), online: true),
        ],
      );
    }
    return Focus(
      autofocus: true,
      child: ScreenBody(
        children: [
          ...alerts,
          MsPageHead(title: s.question),
          // servers and activity side by side when there is room: the log has
          // short rows, at full width it would leave half empty
          MsColumns(
            minWidth: 460,
            children: [
              (
                2,
                MsAutoGrid(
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
      tone: MsTone.stale,
      title: s.offlineTitle,
      text: s.offlineText(app.deps.retryEvery.inSeconds),
      actions: [
        MsButton(label: context.s.actions.retry, icon: MsIcons.refresh, onPressed: app.retry),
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
      tone: MsTone.error,
      title: s.home.hubFullTitle(s.fmt.size(d.free), s.fmt.size(d.total)),
      text: s.home.hubFullText,
      // only an admin does the cleanup; the others just read the text
      actions: [
        if (app.me?.admin ?? false)
          MsButton(
            label: s.home.cleanup,
            icon: MsIcons.trash,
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
      tone: MsTone.free,
      title: s.updateTitle(updates.ready!),
      text: s.updateText,
      actions: [
        MsButton(label: s.later, variant: MsButtonVariant.text, onPressed: app.dismissUpdate),
        MsButton(
          label: s.restartNow,
          variant: MsButtonVariant.primary,
          size: MsButtonSize.medium,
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
    return MsStack(
      children: [
        MsEmptyState(
          icon: MsIcons.server,
          title: s.emptyTitle,
          text: s.emptyText,
          action: admin
              ? MsKey(
                  label: s.createFirst,
                  icon: MsIcons.plus,
                  onPressed: () => app.go(const NewServerRoute()),
                )
              : null,
        ),
        MsText(s.notAdminHint, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
      ],
    );
  }
}
