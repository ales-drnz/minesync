// Players tab: one row per player (avatar generated from the name, never the
// Mojang skin; host, online or last seen, OP, whitelist; play time, deaths,
// mobs killed, distance), with search and sorting.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../state/retry_when_online.dart';
import '../../../widgets/lazy_rows.dart';
import '../server_data.dart';
import '../widgets/load_state.dart';
import '../widgets/tab_head.dart';

/// Sort criterion of the rows.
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

class _PlayersTabState extends State<PlayersTab> with RetryWhenOnline {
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
    _list = watched(HubStateScope.read(context).api.players(widget.space.id));
  }

  @override
  void retryFailed() => _load();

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
      final list = snap.data;
      final v = context.s.server;
      return MsStack(
        gap: 24,
        children: [
          TabHead(
            space: widget.space,
            title: v.tabPlayers,
            more: list == null || list.players.isEmpty ? null : _lead(context, list),
          ),
          if (list == null)
            LoadState(error: snap.error, onRetry: () => setState(_load))
          else if (list.players.isEmpty)
            MsEmptyState(icon: MsIcons.players, title: v.noPlayersTitle, text: v.noPlayersText)
          else
            _body(context, list.players),
        ],
      );
    },
  );

  bool get _whitelist => ServerDataScope.of(context).world.value?.properties?.whitelist ?? false;

  String _lead(BuildContext context, PlayerList list) {
    final app = HubStateScope.of(context);
    final all = list.players;
    return context.s.server.playersLead(
      all.length,
      all.where((p) => p.online).length,
      all.where((p) => p.op).length,
      list.ts > 0 ? context.s.fmt.when(app.localTime(list.ts), app.now()) : null,
      whitelist: _whitelist,
    );
  }

  Widget _body(BuildContext context, List<PlayerInfo> all) {
    final v = context.s.server;
    final q = _query.text.trim().toLowerCase();
    final shown = all.where((p) => playerName(p).toLowerCase().contains(q)).toList()
      ..sort((a, b) => _metric(b, _sort).compareTo(_metric(a, _sort)));
    final lock = widget.space.lock;
    final host = lock == null || lock.stale ? null : lock.name;
    return MsStack(
      children: [
        MsSplitRow(
          gap: 8,
          runGap: 8,
          start: MsTextInput(controller: _query, icon: MsIcons.search, placeholder: v.searchPlayer),
          end: MsWrap(
            children: [
              // the buttons say it themselves to who does not see
              ExcludeSemantics(child: MsText(v.sortBy, tone: MsTextTone.secondary)),
              MsSegmented<PlayerSort>(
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
            ],
          ),
        ),
        if (shown.isEmpty)
          MsText(v.noMatch, tone: MsTextTone.secondary)
        else
          LazyRows(
            count: shown.length,
            row: (context, i) => PlayerRow(
              player: shown[i],
              whitelistOn: _whitelist,
              host: playerName(shown[i]) == host,
              sort: _sort,
            ),
            builder: (context, rows, {required all}) =>
                MsList(semanticLabel: v.tabPlayers, children: rows),
          ),
      ],
    );
  }
}

class PlayerRow extends StatelessWidget {
  const PlayerRow({
    super.key,
    required this.player,
    required this.whitelistOn,
    required this.sort,
    this.host = false,
  });

  final PlayerInfo player;
  final bool whitelistOn;

  /// The figure that decides the order stands out.
  final PlayerSort sort;
  final bool host;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final v = s.server;
    final p = player;
    final name = playerName(p);
    final status = [
      if (host) v.hostShort,
      if (p.online)
        v.playingNow
      else if (p.lastSeen != null)
        v.lastSeen(s.fmt.when(app.localTime(p.lastSeen!), app.now())),
      if (p.op) v.op,
      if (p.whitelisted) v.whitelisted else if (whitelistOn) v.outsideWhitelist,
    ];
    final figures = [
      (PlayerSort.time, v.playTime, v.playTimeValue(s.fmt, p.playTicks)),
      (PlayerSort.deaths, v.deaths, s.fmt.number(p.deaths)),
      (PlayerSort.mobs, v.mobKills, s.fmt.number(p.mobKills)),
      (PlayerSort.distance, v.distance, v.distanceValue(s.lang, p.distanceCm)),
    ];
    return MsRowBox(
      child: Builder(
        builder: (context) {
          final d = PixelScope.of(context).d;
          final large = MediaQuery.textScalerOf(context).scale(1);
          Widget figure((PlayerSort, String, String) f) => MergeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MsText(f.$2, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
                MsText(f.$3, role: f.$1 == sort ? MsTextRole.titleS : MsTextRole.label),
              ],
            ),
          );
          final who = Row(
            spacing: d(16),
            children: [
              MsAvatar(name, cell: 6, decorative: true),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MsText(name, role: MsTextRole.label),
                    if (status.isNotEmpty)
                      MsText(status.join(', '), role: MsTextRole.bodyS, tone: MsTextTone.secondary),
                  ],
                ),
              ),
            ],
          );
          return LayoutBuilder(
            builder: (context, box) {
              final column = d(112 * large);
              if (box.maxWidth < d(240) + 4 * (column + d(16))) {
                return MsStack(
                  gap: 12,
                  children: [
                    who,
                    for (var i = 0; i < 4; i += 2)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: d(16),
                        children: [
                          for (final f in figures.skip(i).take(2)) Expanded(child: figure(f)),
                        ],
                      ),
                  ],
                );
              }
              return Row(
                spacing: d(16),
                children: [
                  Expanded(child: who),
                  for (final f in figures) SizedBox(width: column, child: figure(f)),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
