// A server on the home: icon, lock, players and the main action.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show JoinMain, LockView, joinAddresses;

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
    final view = LockView.of(sp, me: app.me);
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
      variant: MsButtonVariant.text,
      onPressed: () => app.go(ServerRoute(sp.id)),
      trailingIcon: MsIcons.chev,
    );
    // in play: players and duration as labels; otherwise a sentence
    final List<String> meta = switch (view) {
      LockView.playing || LockView.mine => [
        s.playingOnline(l!.info.players.length),
        s.playingSince(f.duration(now.difference(app.localTime(l.since)))),
      ],
      LockView.uploading => [s.playingSince(f.duration(now.difference(app.localTime(l!.since))))],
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
    final address = l == null ? null : joinAddresses(sp).main;
    return MsSlab(
      // only the server being played has a coloured slab
      colors: view.slab(MsTheme.colorsOf(context)),
      semanticLabel: sp.name,
      // the buttons at the bottom: in a row of equal-height slabs they align
      child: MsFillColumn(
        gap: 12,
        fill: MsFill.pushLast,
        children: [
          Row(
            spacing: PixelScope.of(context).d(16),
            children: [
              MsTile(id: sp.id, cell: 8, image: serverIcon(app, sp)),
              Expanded(
                child: MsStack(
                  gap: 4,
                  children: [
                    MsText(sp.name, role: MsTextRole.titleM, fitWords: true),
                    MsText(
                      [...kind, if (sp.head == null) s.stillEmpty].join(', '),
                      tone: MsTextTone.secondary,
                    ),
                  ],
                ),
              ),
            ],
          ),
          MsStateMark(
            icon: view.icon,
            label: [
              view.label(strings),
              if (l != null) LockView.holderOf(sp, app.me) ?? strings.lock.you,
            ].join(', '),
            tone: view.tone,
          ),
          if (meta.isNotEmpty) MsText(meta.join(', '), tone: MsTextTone.secondary),
          if (view == LockView.playing)
            MsWrap(
              children: [
                if (l!.info.players.isNotEmpty) MsAvatars(l.info.players),
                // just the address: everyone knows how to join in Minecraft
                if (address != null)
                  MsText(address, role: MsTextRole.address)
                else
                  MsText(s.addressPending, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
              ],
            ),
          if (view == LockView.mine)
            MsText(here ? s.youHost : s.youHostElsewhere, tone: MsTextTone.secondary),
          if (t != null && t.background) MsProgress(value: t.fraction ?? 0, label: s.prefetch),
          MsWrap(
            children: switch (view) {
              LockView.free => [
                MsKey(label: strings.actions.play, onPressed: () => startPlay(app, sp.id)),
                details,
              ],
              LockView.playing => [
                if (address != null)
                  MsButton(
                    label: strings.actions.copyAddress,
                    icon: MsIcons.copy,
                    onPressed: () => copyText(context, address, done: strings.actions.copied),
                  ),
                details,
              ],
              LockView.uploading => [details],
              // one's own session left hanging: it is resumed from here, as on
              // the server page
              LockView.stale when l!.memberId == app.me?.id => [
                MsKey(
                  label: sv.resume,
                  warm: true,
                  onPressed: app.connection == Connection.online
                      ? () => startPlay(app, sp.id, force: true, expect: l)
                      : null,
                ),
                details,
              ],
              LockView.stale => [
                MsButton(
                  label: s.whatToDo,
                  icon: MsIcons.info,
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
                    icon: MsIcons.terminal,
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
