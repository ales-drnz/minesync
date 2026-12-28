// Session statistics.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/page.dart';
import '../server_data.dart';
import '../widgets/load_state.dart';
import '../widgets/rank_row.dart';

class StatsPanel extends StatelessWidget {
  const StatsPanel();

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final v = s.server;
    final f = s.fmt;
    final d = ServerDataScope.of(context);
    final st = d.stats.value;
    if (st == null) {
      return MsPanel(
        title: v.statsTitle,
        child: LoadState(error: d.stats.error, onRetry: d.reload),
      );
    }
    if (st.sessions.isEmpty) {
      return MsPanel(
        title: v.statsTitle,
        child: MsText.small(v.noSessions, tone: MsTextTone.secondary),
      );
    }
    final now = app.now();
    int lengthOf(SessionRecord r) => (r.end ?? now.millisecondsSinceEpoch) - r.start;
    final ended = st.sessions.where((r) => r.ended != SessionEnd.ongoing).toList();
    final avg = ended.isEmpty ? null : ended.map(lengthOf).reduce((a, b) => a + b) ~/ ended.length;
    final longest = st.sessions.reduce((a, b) => lengthOf(a) >= lengthOf(b) ? a : b);
    final last = st.sessions.first;
    // only the rankings with data: an empty column wasted a third of the panel;
    // for the empty ones a row remains at the bottom
    final rankings = [
      (v.playHours, v.playHoursNote, st.play),
      (v.hostHours, v.hostHoursNote, st.hosting),
    ];
    final empty = [
      for (final r in rankings)
        if (r.$3.isEmpty) r.$1,
    ];
    return MsPanel(
      title: v.statsTitle,
      semanticLabel: v.statsTitle,
      child: MsStack(
        gap: 16,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AutoGrid(
            minWidth: 300,
            gap: 24,
            children: [
              MsStack(
                gap: 12,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MsText.label(v.sessionsTitle, tone: MsTextTone.secondary),
                  MsStat(
                    value: '${st.sessions.length}',
                    label: v.sessionsLabel(st.sessions.length),
                    icon: const MsIcon(MsIcons.clock),
                  ),
                  MsFacts([
                    if (avg != null) MsFact(v.average, f.duration(Duration(milliseconds: avg))),
                    MsFact(
                      v.longest,
                      '${f.duration(Duration(milliseconds: lengthOf(longest)))} (${longest.name})',
                    ),
                    MsFact(
                      v.lastOne,
                      last.ended == SessionEnd.ongoing
                          ? v.ongoing
                          : f.when(app.localTime(last.start), now),
                    ),
                  ]),
                ],
              ),
              for (final (title, note, entries) in rankings)
                if (entries.isNotEmpty) _Ranking(title: title, note: note, entries: entries),
            ],
          ),
          MsText.small(
            [for (final t in empty) '$t: ${v.noRanking}', v.keptNote(st.kept)].join(' '),
            tone: MsTextTone.secondary,
          ),
        ],
      ),
    );
  }
}

/// Ranking: position, avatar, name, hours, bar relative to the first.
class _Ranking extends StatelessWidget {
  const _Ranking({required this.title, required this.note, required this.entries});

  final String title;
  final String note;
  final List<RankEntry> entries;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    // no `1 << 62` as a cap: in the web build compiled to JavaScript shifts are
    // 32-bit, it would give 0 and clamp(1, 0) would throw
    final top = entries.isEmpty || entries.first.ms < 1 ? 1 : entries.first.ms;
    return MsStack(
      gap: 12,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MsText.label(title, tone: MsTextTone.secondary),
        if (entries.isEmpty)
          MsText.small(s.server.noRanking, tone: MsTextTone.secondary)
        else
          for (final (i, e) in entries.take(5).indexed)
            RankRow(rank: i + 1, name: e.name, value: hoursOf(s.fmt, e.ms), fraction: e.ms / top),
        MsText.small(note, tone: MsTextTone.secondary),
      ],
    );
  }
}
