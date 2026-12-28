// Home: notices (hub out of reach, its disk, update), the servers and the
// activity. «New server» is in the sidebar. With no servers: what one is, and
// «Create the first server» for admins.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import '../../dialogs/gc_dialog.dart';
import '../../l10n/l10n.dart';
import '../../shell/offline_notice.dart';
import '../../state/app_state.dart';
import '../common.dart';
import 'home_server.dart';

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
    final none = app.spaces.isEmpty;
    final online = app.connection == Connection.online;
    final disk = app.hub?.disk;
    final updateReady = app.deps.platform.updates.ready != null && !app.updateDismissed;
    if (none && online) return _EmptyHome(notice: updateReady ? const _UpdateAlert() : null);
    final offline = app.connection == Connection.offline;
    return Focus(
      autofocus: true,
      child: ScreenBody(
        children: [
          if (offline) const HubOffline(),
          if (disk != null && DiskLevel.of(disk) != DiskLevel.fine) _DiskAlert(DiskLevel.of(disk)),
          if (updateReady) const _UpdateAlert(),
          MsColumns(
            // the filters of the activity fit in one line, in Italian too
            minWidth: 375,
            children: [
              (
                16,
                MsStack(
                  gap: 20,
                  children: [
                    MsPageHead(title: context.s.shell.servers),
                    if (none && !offline) const _Loading(),
                    // the times on the slabs go on by themselves
                    Ticking(
                      builder: (_) => MsStack(
                        gap: 8,
                        children: [
                          for (final sp in app.spaces) HomeServer(key: ValueKey(sp.id), space: sp),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (!none) (9, const _Activity()),
            ],
          ),
        ],
      ),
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

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final events = app.events;
    final more = !app.olderEventsEnd && app.connection == Connection.online;
    return ActivityPanel(
      events: events,
      serverName: (id) => app.space(id)?.name,
      filter: _filter,
      limit: _limit,
      hasOlder: more,
      loading: app.olderEventsLoading,
      failed: app.olderEventsError != null,
      onFilter: (f) => setState(() {
        _filter = f;
        _limit = activityStep;
      }),
      onOlder: () {
        setState(() => _limit += activityStep);
        // not enough in memory: the page before is asked for right away
        if (more && _filter.of(events).length < _limit) unawaited(app.loadOlderEvents());
      },
    );
  }
}

class _DiskAlert extends StatelessWidget {
  const _DiskAlert(this.level);
  final DiskLevel level;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s;
    final d = app.hub!.disk;
    final full = level == DiskLevel.full;
    return MsAlert(
      tone: level.tone,
      icon: MsIcons.disk,
      title: s.home.hubFullTitle(s.fmt.size(d.free), s.fmt.size(d.total), full: full),
      text: s.home.hubFullText(full: full),
      // only an admin does the cleanup; the others just read the text
      actions: [
        if (app.me?.admin ?? false)
          MsButton(
            label: s.home.cleanup,
            variant: MsButtonVariant.primary,
            size: MsButtonSize.medium,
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
      tone: MsTone.play,
      icon: MsIcons.refresh,
      title: s.updateTitle(updates.ready!),
      text: s.updateText,
      actions: [
        MsButton(label: s.later, onPressed: app.dismissUpdate),
        MsButton(
          label: s.restartNow,
          variant: MsButtonVariant.primary,
          size: MsButtonSize.medium,
          // never while hosting a server: the button in the bar remains
          onPressed: app.hosting ? null : updates.restart,
        ),
      ],
    );
  }
}

/// The servers are being read.
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return MsLoading(
      label: context.s.actions.loading,
      child: MsStack(
        gap: 48,
        children: [
          for (var i = 0; i < 3; i++)
            Row(
              spacing: g.d(20),
              children: const [
                MsSkeleton(width: 96, height: 96),
                Expanded(
                  child: MsStack(
                    gap: 12,
                    children: [
                      MsSkeleton(part: .4, height: 28),
                      MsSkeleton(part: .64),
                      MsSkeleton(part: .52),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _EmptyHome extends StatelessWidget {
  const _EmptyHome({this.notice});
  final Widget? notice;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.home;
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final pad = EdgeInsets.all(pagePadding(context));
    final quiet = MsSlabColors.of(c, MsTone.neutral);
    return Stack(
      children: [
        Positioned.fill(
          child: MsLandscape(
            id: 'first',
            cell: MsTheme.phoneOf(context) ? 8 : 16,
            house: 17,
            colors: MsSlabColors(
              accent: quiet.accent,
              onAccent: quiet.onAccent,
              slab: c.surface,
              ink: c.onSurface,
              relief: c.surfaceContainer,
            ),
          ),
        ),
        Column(
          children: [
            if (notice != null) Padding(padding: pad.copyWith(bottom: 0), child: notice),
            Expanded(
              child: Align(
                alignment: const Alignment(0, -.3),
                child: SingleChildScrollView(
                  padding: pad,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: g.d(640)),
                    child: MsStack(
                      gap: 24,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MsStack(
                          children: [
                            Semantics(
                              header: true,
                              child: MsText(s.emptyTitle, role: MsTextRole.display, fitWords: true),
                            ),
                            MsText(s.emptyText, role: MsTextRole.bodyL),
                          ],
                        ),
                        if (app.me?.admin ?? false)
                          MsKey(
                            label: s.createFirst,
                            icon: MsIcons.plus,
                            onPressed: () => app.go(const NewServerRoute()),
                          ),
                        MsText(s.notAdminHint, tone: MsTextTone.secondary),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
