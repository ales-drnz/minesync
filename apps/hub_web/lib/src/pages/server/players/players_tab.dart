// Players tab: one card per player (avatar generated from the name, never the
// Mojang skin; OP, whitelist, online; play time, deaths, mobs killed,
// distance), search, sorting and rankings per game.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../server_data.dart';
import '../widgets/load_state.dart';
import '../widgets/rank_row.dart';

/// Sort criterion of the cards.
enum PlayerSort { time, deaths, mobs, distance }

int _metric(PlayerInfo p, PlayerSort k) => switch (k) {
  PlayerSort.time => p.playTicks,
  PlayerSort.deaths => p.deaths,
  PlayerSort.mobs => p.mobKills,
  PlayerSort.distance => p.distanceCm,
};

/// Name to show: the known one or the start of the uuid.
String playerName(PlayerInfo p) => p.name ?? p.uuid.split('-').first;

class PlayersTab extends StatefulWidget {
  const PlayersTab({super.key, required this.space});
  final SpaceSummary space;

  @override
  State<PlayersTab> createState() => _PlayersTabState();
}

class _PlayersTabState extends State<PlayersTab> {
  late Future<PlayerList> _list;
  final _query = TextEditingController();
  var _sort = PlayerSort.time;

  @override
  void initState() {
    super.initState();
    _load();
    _query.addListener(() => setState(() {}));
  }

  void _load() {
    _list = HubStateScope.read(context).api.players(widget.space.id);
  }

  @override
  void didUpdateWidget(PlayersTab old) {
    super.didUpdateWidget(old);
    // new HEAD or someone joined/left: reread
    if (old.space.headDigest != widget.space.headDigest ||
        old.space.lock?.info.players.join() != widget.space.lock?.info.players.join()) {
      setState(_load);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PlayerList>(
    future: _list,
    builder: (context, snap) {
      if (!snap.hasData) return LoadState(error: snap.error, onRetry: () => setState(_load));
      return _body(context, snap.data!);
    },
  );

  Widget _body(BuildContext context, PlayerList list) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final v = s.server;
    final all = list.players;
    if (all.isEmpty) {
      return MsEmptyState(icon: MsIcons.players, title: v.noPlayersTitle, text: v.noPlayersText);
    }
    final whitelistOn = ServerDataScope.of(context).world.value?.properties?.whitelist ?? false;
    final q = _query.text.trim().toLowerCase();
    final shown = all.where((p) => q.isEmpty || playerName(p).toLowerCase().contains(q)).toList()
      ..sort((a, b) => _metric(b, _sort).compareTo(_metric(a, _sort)));
    final online = all.where((p) => p.online).length;
    final ops = all.where((p) => p.op).length;
    final when = list.ts > 0 ? s.fmt.clock(app.localTime(list.ts)) : null;
    final host = widget.space.lock?.stale == false ? widget.space.lock!.name : null;
    return MsStack(
      gap: 16,
      children: [
        MsSectionHead(
          v.playersCount(all.length),
          text: v.playersLead(online, ops, whitelistOn, s.fmt.gen(list.n), when),
        ),
        MsSplitRow(
          start: MsTextInput(
            controller: _query,
            icon: MsIcons.search,
            placeholder: v.searchPlayer,
            semanticLabel: v.searchPlayer,
          ),
          end: MsSegmented<PlayerSort>(
            semanticLabel: v.sortBy,
            value: _sort,
            segments: [
              for (final k in PlayerSort.values)
                MsSegment(
                  value: k,
                  label: switch (k) {
                    PlayerSort.time => v.sortTime,
                    PlayerSort.deaths => v.sortDeaths,
                    PlayerSort.mobs => v.sortMobs,
                    PlayerSort.distance => v.sortDistance,
                  },
                ),
            ],
            onChanged: (k) => setState(() => _sort = k),
          ),
        ),
        if (shown.isEmpty)
          MsText(v.noMatch, tone: MsTextTone.secondary)
        else
          MsAutoGrid(
            minWidth: 280,
            children: [
              for (final p in shown)
                PlayerCard(player: p, whitelistOn: whitelistOn, host: playerName(p) == host),
            ],
          ),
        Padding(
          padding: EdgeInsets.only(top: PixelScope.of(context).d(16)),
          child: _Leaderboards(players: all),
        ),
      ],
    );
  }
}

class PlayerCard extends StatelessWidget {
  const PlayerCard({super.key, required this.player, required this.whitelistOn, this.host = false});

  final PlayerInfo player;
  final bool whitelistOn;
  final bool host;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final v = s.server;
    final p = player;
    final name = playerName(p);
    final outside = whitelistOn && !p.whitelisted;
    // a single data row: last time (or the host), OP, whitelist; «Online» is
    // the only pill
    final status = [
      if (p.online && host) v.hostShort,
      if (!p.online && p.lastSeen != null) s.fmt.when(app.localTime(p.lastSeen!), app.now()),
      if (p.op) v.op,
      if (p.whitelisted) v.whitelist,
      if (outside) v.outsideWhitelist,
    ];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: name,
      child: MsPane(
        padding: 16,
        child: MsStack(
          children: [
            Row(
              spacing: PixelScope.of(context).d(16),
              children: [
                MsAvatar(name, cell: 6, decorative: true),
                Expanded(
                  child: MsStack(
                    gap: 4,
                    children: [
                      MsWrap(
                        children: [
                          MsText(name, role: MsTextRole.titleS),
                          if (p.online)
                            MsStateMark(icon: MsIcons.play, label: v.online, tone: MsTone.play),
                        ],
                      ),
                      if (status.isNotEmpty)
                        MsText(
                          status.join(', '),
                          role: MsTextRole.bodyS,
                          tone: MsTextTone.secondary,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            MsFacts([
              MsFact(v.playTime, v.playTimeValue(s.fmt, p.playTicks)),
              MsFact(v.deaths, s.fmt.number(p.deaths)),
              MsFact(v.mobKills, s.fmt.number(p.mobKills)),
              MsFact(v.distance, v.distanceValue(s.lang, p.distanceCm)),
            ]),
          ],
        ),
      ),
    );
  }
}

class _Leaderboards extends StatelessWidget {
  const _Leaderboards({required this.players});
  final List<PlayerInfo> players;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final v = s.server;
    Widget board(PlayerSort k, String title, String Function(PlayerInfo) value) {
      final top = [...players.where((p) => _metric(p, k) > 0)]
        ..sort((a, b) => _metric(b, k).compareTo(_metric(a, k)));
      final best = top.isEmpty ? 1 : _metric(top.first, k);
      return MsStack(
        gap: 12,
        children: [
          MsText(title, role: MsTextRole.label),
          if (top.isEmpty)
            MsText(v.noRanking, tone: MsTextTone.secondary)
          else
            for (final (i, p) in top.take(5).indexed)
              RankRow(
                rank: i + 1,
                name: playerName(p),
                value: value(p),
                fraction: _metric(p, k) / best,
              ),
        ],
      );
    }

    return MsStack(
      gap: 16,
      children: [
        MsSectionHead(v.boardsTitle, text: v.boardsNote),
        MsAutoGrid(
          minWidth: 300,
          gap: 32,
          children: [
            board(PlayerSort.time, v.playTime, (p) => v.hoursValue(s.fmt, p.playTicks)),
            board(PlayerSort.mobs, v.mobKills, (p) => s.fmt.number(p.mobKills)),
            board(
              PlayerSort.distance,
              v.distanceWalked,
              (p) => v.distanceValue(s.lang, p.distanceCm),
            ),
            board(PlayerSort.deaths, v.deaths, (p) => s.fmt.number(p.deaths)),
          ],
        ),
      ],
    );
  }
}
