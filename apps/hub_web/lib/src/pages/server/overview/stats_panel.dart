// Session statistics.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../server_data.dart';
import '../widgets/fact_rows.dart';
import '../widgets/load_state.dart';

class StatsPanel extends StatelessWidget {
  const StatsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final d = ServerDataScope.of(context);
    final v = context.s.server;
    final st = d.stats.value;
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(v.statsTitle),
        if (st == null)
          LoadState(error: d.stats.error, onRetry: d.reload)
        else if (st.sessions.isEmpty)
          MsText(v.noSessions, tone: MsTextTone.secondary)
        else
          _figures(context, st),
      ],
    );
  }

  Widget _figures(BuildContext context, SpaceStats st) {
    final app = HubStateScope.of(context);
    final v = context.s.server;
    final f = context.s.fmt;
    final now = app.now();
    int lengthOf(SessionRecord r) => (r.end ?? now.millisecondsSinceEpoch) - r.start;
    String length(int ms) => f.duration(Duration(milliseconds: ms));
    final ended = st.sessions.where((r) => r.ended != SessionEnd.ongoing).toList();
    final longest = st.sessions.reduce((a, b) => lengthOf(a) >= lengthOf(b) ? a : b);
    final last = st.sessions.first;
    String ranking(List<RankEntry> entries) => entries.isEmpty
        ? v.noRanking
        : entries.take(5).map((e) => '${e.name} ${hoursOf(f, e.ms)}').join(', ');
    return MsStack(
      children: [
        MsStats(
          semanticLabel: v.statsTitle,
          children: [
            MsStat(value: '${st.sessions.length}', label: v.sessionsLabel(st.sessions.length)),
            if (ended.isNotEmpty)
              MsStat(
                value: length(ended.map(lengthOf).reduce((a, b) => a + b) ~/ ended.length),
                label: v.average,
              ),
          ],
        ),
        FactRows([
          MsFact(v.playHours, ranking(st.play)),
          MsFact(v.hostHours, ranking(st.hosting)),
          MsFact(v.longest, '${length(lengthOf(longest))}, ${longest.name}'),
          MsFact(
            v.lastOne,
            last.ended == SessionEnd.ongoing ? v.ongoing : f.when(app.localTime(last.start), now),
          ),
        ]),
        MsText(v.keptNote(st.kept), role: MsTextRole.bodyS, tone: MsTextTone.secondary),
      ],
    );
  }
}
