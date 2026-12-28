// A server on the home: icon, lock, players and the main action.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';
import '../common.dart';
import '../start_play.dart';

/// A server's card: lock, who is playing, address or prefetch, actions.
class ServerCard extends StatefulWidget {
  const ServerCard({super.key, required this.space});
  final SpaceSummary space;

  @override
  State<ServerCard> createState() => _ServerCardState();
}

class _ServerCardState extends State<ServerCard> {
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
    return ListenableBuilder(listenable: ss, builder: (context, _) => _card(context, app, ss));
  }

  Widget _card(BuildContext context, AppState app, SpaceState ss) {
    final strings = context.s;
    final s = strings.home;
    final sv = strings.server;
    final f = strings.fmt;
    final sp = widget.space;
    final now = app.now();
    final view = lockViewOf(sp, app.me);
    final l = sp.lock;
    final layout = ss.layout;
    // the copy on this PC if there is one, otherwise what the hub knows of HEAD
    final loader = layout?.loader ?? sp.world?.loader?.name;
    final mc = layout?.mcVersion ?? sp.world?.mcVersion;
    final kind = strings.world.facts(profile: sp.profile, minecraft: mc, loader: loader);
    final last = sp.lastSession;
    // as tall as the button beside it («Play», «Copy address»…)
    final details = MsButton(
      label: sv.details,
      variant: MsButtonVariant.ghost,
      trailing: const MsIcon(MsIcons.chev),
      onPressed: () => app.go(ServerRoute(sp.id)),
    );
    // in play: players and duration as labels; otherwise a sentence
    final List<String> meta = switch (view) {
      LockView.play || LockView.mine => [
        s.playingOnline(l!.info.players.length),
        s.playingSince(f.duration(now.difference(app.localTime(l.since)))),
      ],
      LockView.saving => [s.playingSince(f.duration(now.difference(app.localTime(l!.since))))],
      LockView.stale => [
        if (l!.lastBeat > 0) s.staleMeta(f.duration(now.difference(app.localTime(l.lastBeat)))),
      ],
      LockView.free => [
        last != null
            ? s.freeMeta(last.name, f.ago(app.localTime(last.end ?? last.start), now))
            : sp.head == null
            ? s.freeNever
            : s.freeMeta(sp.head!.author, f.ago(app.localTime(sp.head!.ts), now)),
      ],
    };
    final t = ss.transfer;
    final here = app.session?.space == sp.id;
    final address = l == null ? null : joinAddress(sp);
    return MsCard(
      kind: MsCardKind.static,
      semanticLabel: sp.name,
      // the buttons at the bottom: in a row of equal-height cards they align
      child: MsFillColumn(
        gap: 12,
        fill: MsFill.pushLast,
        children: [
          Row(
            children: [
              // as tall as the name and labels beside it (28 + 4 + 20), 16 from
              // the text
              ServerTile(id: sp.id, size: 52, iconUrl: serverIconUrl(app, sp.id, sp.head?.n)),
              SizedBox(width: PixelScope.of(context).d(16)),
              Expanded(
                child: MsStack(
                  gap: 4,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MsText.h3(sp.name),
                    MsMeta([...kind, if (sp.head == null) s.stillEmpty]),
                  ],
                ),
              ),
            ],
          ),
          MsRow(
            gap: 8,
            children: [
              lockBadge(context, sp),
              if (view == LockView.play || view == LockView.mine || view == LockView.saving)
                MsMeta(meta)
              else
                for (final m in meta) MsText.small(m, tone: MsTextTone.secondary),
            ],
          ),
          if (view == LockView.play)
            MsRow(
              gap: 8,
              children: [
                if (l!.info.players.isNotEmpty) MsAvatarStack(names: l.info.players),
                // just the address: everyone knows how to join in Minecraft
                if (address != null)
                  MsCode(address)
                else
                  MsText.small(s.addressPending, tone: MsTextTone.secondary),
              ],
            ),
          if (view == LockView.mine)
            MsText.small(here ? s.youHost : s.youHostElsewhere, tone: MsTextTone.secondary),
          if (t != null && t.background)
            MsStack(
              gap: 4,
              children: [
                MsProgressMeta(
                  start: MsText.small(s.prefetch),
                  end: MsText.small(f.percent(t.fraction ?? 0), weight: 700, tabular: true),
                ),
                MsProgress(value: t.fraction ?? 0, thin: true, semanticLabel: s.prefetch),
              ],
            ),
          MsRow(
            gap: 8,
            children: switch (view) {
              LockView.free => [
                MsButton(
                  label: strings.actions.play,
                  variant: MsButtonVariant.primary,
                  icon: const MsIcon(MsIcons.play),
                  onPressed: () => startPlay(app, sp.id),
                ),
                details,
              ],
              LockView.play => [
                if (address != null)
                  MsButton(
                    label: strings.actions.copyAddress,
                    icon: const MsIcon(MsIcons.copy),
                    onPressed: () => copyText(context, address, strings.actions.copied),
                  ),
                details,
              ],
              LockView.saving => [details],
              // one's own session left hanging: it is resumed from here, as on
              // the server page
              LockView.stale when l!.memberId == app.me?.id => [
                MsButton(
                  label: sv.resume,
                  variant: MsButtonVariant.warn,
                  icon: const MsIcon(MsIcons.play),
                  onPressed: app.connection == Connection.online
                      ? () => startPlay(app, sp.id, force: true, expect: l)
                      : null,
                ),
                details,
              ],
              LockView.stale => [
                MsButton(
                  label: s.whatToDo,
                  icon: const MsIcon(MsIcons.info),
                  onPressed: () => app.go(ServerRoute(sp.id)),
                ),
                details,
              ],
              // the session opens only if it really runs in this window
              LockView.mine => [
                if (here)
                  MsButton(
                    label: s.openSession,
                    variant: MsButtonVariant.primary,
                    icon: const MsIcon(MsIcons.terminal),
                    onPressed: () => app.go(ServerRoute(sp.id)),
                  ),
                details,
              ],
            },
          ),
        ],
      ),
    );
  }
}
