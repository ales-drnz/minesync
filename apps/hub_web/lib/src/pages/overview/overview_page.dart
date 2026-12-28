// Overview (`/`): header with «New server» (admin), hub disk almost full
// notice, summary (servers, open now, players now, disk), server cards and live
// Activity feed.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show LockView;

import '../../l10n/l10n.dart';
import '../../router.dart';
import '../../state/hub_state.dart';
import '../../widgets/page.dart';
import 'activity_panel.dart';
import 'new_server_dialog.dart';
import 'server_card.dart';

/// Disk almost full: less than 10 % free or less than twice the threshold below
/// which the hub refuses saves (like the `disk` event).
bool hubDiskLow(DiskInfo? d) =>
    d != null && d.total > 0 && (d.free < d.total ~/ 10 || d.free < d.minFree * 2);

class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final o = s.overview;
    final hub = app.hub;
    final Widget worlds = app.spacesLoaded && app.spaces.isEmpty
        ? const _EmptyWorlds()
        : MsAutoGrid(
            children: [for (final sp in app.spaces) ServerCard(key: ValueKey(sp.id), space: sp)],
          );
    return PageBody(
      title: o.pageTitle,
      children: [
        MsPageHead(
          title: o.title,
          text: hub == null
              ? null
              : hub.dnsZone == null
              ? hub.name
              : '${hub.name} (${hub.dnsZone})',
          actions: [
            if (app.isAdmin)
              MsButton(
                label: o.newServer,
                variant: MsButtonVariant.primary,
                icon: MsIcons.plus,
                onPressed: () => showNewServerDialog(context),
              ),
          ],
        ),
        if (hubDiskLow(hub?.disk)) _DiskAlert(disk: hub!.disk),
        if (hub != null) const _Stats(),
        MsColumns(
          children: [
            (3, MsStack(children: [MsSectionHead(o.worlds), worlds])),
            (2, const ActivityPanel()),
          ],
        ),
      ],
    );
  }
}

class _DiskAlert extends StatelessWidget {
  const _DiskAlert({required this.disk});
  final DiskInfo disk;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final o = s.overview;
    final f = s.fmt;
    final text = o.diskText(
      f.size(disk.free),
      f.size(disk.total),
      f.percentSpaced(disk.free / disk.total),
      f.size(disk.minFree),
    );
    return MsAlert(
      tone: MsTone.stale,
      title: o.diskTitle,
      text: app.isAdmin ? text : '$text ${o.diskMemberNote}',
      actions: [
        if (app.isAdmin)
          MsButton(
            label: o.diskAction,
            icon: MsIcons.disk,
            onPressed: () => context.go(HubRoutes.adminSection(AdminSection.history)),
          ),
      ],
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats();

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final o = s.overview;
    final f = s.fmt;
    final disk = app.hub!.disk;
    final open = app.spaces.where((sp) => LockView.of(sp, me: app.me).isOpen).toList();
    final players = {for (final sp in open) ...sp.lock!.info.players}.toList();
    final used = disk.total <= 0 ? 0.0 : (disk.total - disk.free) / disk.total;
    return MsStats(
      semanticLabel: o.statsLabel,
      children: [
        MsStat(value: '${app.spaces.length}', label: o.statServers),
        MsStat(value: '${open.length}', label: o.statOpen),
        MsStat(
          value: '${players.length}',
          label: o.statPlayers,
          detail: players.isEmpty
              ? null
              : MsText(f.names(players), role: MsTextRole.bodyS, tone: MsTextTone.secondary),
        ),
        MsStat(
          value: f.percentSpaced(used),
          label: o.statDisk,
          detail: SizedBox(
            width: PixelScope.of(context).d(240),
            child: MsStack(
              gap: 4,
              children: [
                MsProgress(
                  value: used,
                  flat: true,
                  tone: hubDiskLow(disk) ? MsTone.stale : null,
                  semanticLabel: o.statDiskBar,
                ),
                MsText(
                  o.diskFreeOf(f.size(disk.free), f.size(disk.total)),
                  role: MsTextRole.bodyS,
                  tone: MsTextTone.secondary,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyWorlds extends StatelessWidget {
  const _EmptyWorlds();

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final o = context.s.overview;
    return MsEmptyState(
      icon: MsIcons.server,
      title: o.emptyTitle,
      text: app.isAdmin ? o.emptyAdmin : o.emptyMember,
      action: app.isAdmin
          ? MsButton(
              label: o.newServer,
              size: MsButtonSize.large,
              icon: MsIcons.plus,
              onPressed: () => showNewServerDialog(context),
            )
          : null,
    );
  }
}
