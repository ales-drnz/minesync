// The servers (`/`): «New server» for admins, notice for the disk of the hub,
// its figures, the servers and the activity.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' hide HubConnection;

import '../../l10n/l10n.dart';
import '../../router.dart';
import '../../state/hub_state.dart';
import '../../widgets/feedback.dart';
import '../../widgets/page.dart';
import 'new_server_dialog.dart';

class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final o = context.s.overview;
    final hub = app.hub;
    final none = app.spaces.isEmpty;
    final level = hub == null ? DiskLevel.fine : DiskLevel.of(hub.disk);
    return PageBody(
      title: o.title,
      children: [
        MsPageHead(
          title: o.title,
          text: hub == null
              ? null
              : hub.dnsZone == null
              ? hub.name
              : '${hub.name} (${hub.dnsZone})',
          // without servers the button is where they will be
          actions: [if (app.isAdmin && !none) const _NewServerButton()],
        ),
        if (level != DiskLevel.fine) _DiskAlert(disk: hub!.disk, level: level),
        if (hub != null) const _Stats(),
        MsColumns(
          // the filters of the activity fit in one line, in Italian too
          minWidth: 375,
          children: [
            (
              2,
              !none
                  ? const _Servers()
                  : app.spacesLoaded
                  ? const _Empty()
                  : app.connection == HubConnection.offline
                  ? const SizedBox.shrink()
                  : const _Loading(),
            ),
            (1, const _Activity()),
          ],
        ),
      ],
    );
  }
}

class _NewServerButton extends StatelessWidget {
  const _NewServerButton();

  @override
  Widget build(BuildContext context) => MsButton(
    label: context.s.overview.newServer,
    variant: MsButtonVariant.primary,
    icon: MsIcons.plus,
    onPressed: () => showNewServerDialog(context),
  );
}

class _Servers extends StatelessWidget {
  const _Servers();

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    // the times on the slabs go on by themselves
    return Ticking(
      builder: (context) =>
          MsStack(gap: 8, children: [for (final sp in app.spaces) _slab(context, app, sp)]),
    );
  }

  Widget _slab(BuildContext context, HubState app, SpaceSummary sp) {
    final address = joinAddresses(sp).main;
    return ServerSlab(
      key: ValueKey(sp.id),
      space: sp,
      me: app.me,
      image: app.platform.networkImage(app.api.iconUrl(sp.id)),
      onPressed: () => context.go(HubRoutes.server(sp.id)),
      actions: [
        if (LockView.of(sp, me: app.me).isOpen && address != null)
          MsButton(
            label: context.s.actions.copyAddress,
            icon: MsIcons.copy,
            onPressed: () => copyToClipboard(context, address),
          ),
      ],
    );
  }
}

class _Activity extends StatefulWidget {
  const _Activity();

  @override
  State<_Activity> createState() => _ActivityState();
}

class _ActivityState extends State<_Activity> {
  var _filter = ActivityFilter.all;
  var _limit = activityStep;
  var _failed = false;

  Future<void> _older(HubState app) async {
    setState(() {
      _limit += activityStep;
      _failed = false;
    });
    // not enough in memory: the page before is asked for right away
    if (!app.eventsMore || _filter.of(app.events).length >= _limit) return;
    try {
      await app.loadOlderEvents();
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    return ActivityPanel(
      events: app.events,
      serverName: (id) => app.space(id)?.name,
      filter: _filter,
      limit: _limit,
      hasOlder: app.eventsMore && app.events.isNotEmpty,
      loading: app.loadingOlder,
      failed: _failed,
      onFilter: (f) => setState(() {
        _filter = f;
        _limit = activityStep;
      }),
      onOlder: () => unawaited(_older(app)),
    );
  }
}

class _DiskAlert extends StatelessWidget {
  const _DiskAlert({required this.disk, required this.level});
  final DiskInfo disk;
  final DiskLevel level;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final o = s.overview;
    final f = s.fmt;
    final full = level == DiskLevel.full;
    final text = o.diskText(
      f.size(disk.free),
      f.size(disk.total),
      f.percentSpaced(disk.free / disk.total),
      f.size(disk.minFree),
      full: full,
    );
    return MsAlert(
      tone: level.tone,
      icon: MsIcons.disk,
      title: o.diskTitle(full: full),
      text: app.isAdmin ? text : '$text ${o.diskMemberNote}',
      actions: [
        if (app.isAdmin)
          MsButton(
            label: o.diskAction,
            variant: MsButtonVariant.primary,
            size: MsButtonSize.medium,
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
    final g = PixelScope.of(context);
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
              : ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: g.d(280)),
                  child: MsText(
                    f.names(players),
                    maxLines: 2,
                    role: MsTextRole.bodyS,
                    tone: MsTextTone.secondary,
                  ),
                ),
        ),
        MsStat(
          value: f.percentSpaced(used),
          label: o.statDisk(f.size(disk.free), f.size(disk.total)),
          detail: SizedBox(
            width: MsTheme.phoneOf(context) ? double.infinity : g.d(400),
            child: MsProgress(
              value: used,
              flat: true,
              tone: DiskLevel.of(disk) == DiskLevel.fine ? null : DiskLevel.of(disk).tone,
              semanticLabel: o.statDiskBar,
            ),
          ),
        ),
      ],
    );
  }
}

/// The servers are being read.
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => MsLoading(
    label: context.s.actions.loading,
    child: const MsStack(
      gap: 12,
      children: [MsSkeleton(part: .4, height: 28), MsSkeleton(part: .64), MsSkeleton(part: .52)],
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final admin = HubStateScope.of(context).isAdmin;
    final o = context.s.overview;
    return MsEmptyState(
      icon: MsIcons.server,
      title: o.emptyTitle,
      text: admin ? o.emptyAdmin : o.emptyMember,
      action: admin ? const _NewServerButton() : null,
    );
  }
}
