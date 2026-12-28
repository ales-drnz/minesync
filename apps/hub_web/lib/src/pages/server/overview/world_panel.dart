// The world (level.dat) and the server (server.properties).
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../server_data.dart';
import '../widgets/copy_value.dart';
import '../widgets/load_state.dart';

class WorldPanel extends StatelessWidget {
  const WorldPanel();

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final v = s.server;
    final f = s.fmt;
    final d = ServerDataScope.of(context);
    final w = d.world.value;
    final Widget child;
    if (w == null) {
      child = LoadState(error: d.world.error, onRetry: d.reload);
    } else if (w.n == 0) {
      child = MsText.small(v.noSaveYet, tone: MsTextTone.secondary);
    } else if (w.level == null) {
      child = MsText.small(v.noLevel, tone: MsTextTone.secondary);
    } else {
      final lv = w.level!;
      final version = [
        lv.version ?? w.chip.mcVersion,
        if (w.chip.loader case final lo?) s.world.loader(lo.name),
      ].nonNulls.toList();
      child = MsFacts([
        if (lv.name != null) MsFact(v.worldName, lv.name!),
        if (version.isNotEmpty) MsFact(v.worldVersion, version.join(', '), child: MsMeta(version)),
        if (lv.difficulty != null)
          MsFact(
            v.difficulty,
            v.difficultyName(lv.difficulty!),
            child: MsText.rich(
              [
                MsSpan(v.difficultyName(lv.difficulty!), strong: true),
                if (lv.hardcore != null) MsSpan(' (${v.hardcore(lv.hardcore!)})'),
              ],
              kind: MsTextKind.small,
              strongWeight: 600,
            ),
          ),
        if (lv.gameMode != null) MsFact(v.gameMode, v.gameModeName(lv.gameMode!)),
        if (lv.day != null)
          MsFact(
            v.worldTime,
            v.dayLine(s.fmt.number(lv.day!), lv.timeTicks == null ? null : lv.timeTicks! ~/ 72000),
          ),
        if (lv.spawn case final p?)
          MsFact(
            v.spawn,
            'X ${p.x}, Y ${p.y}, Z ${p.z}',
            child: MsText.mono('X ${_minus(p.x)}, Y ${_minus(p.y)}, Z ${_minus(p.z)}', weight: 600),
          ),
        if (lv.seed != null)
          MsFact(
            v.seed,
            lv.seed!,
            child: CopyValue(value: lv.seed!, copyLabel: v.copySeed),
          ),
      ]);
    }
    return MsPanel(
      title: v.worldTitle,
      actions: [
        if (w != null && w.n > 0) MsText.small(v.fromLevel(f.gen(w.n)), tone: MsTextTone.secondary),
      ],
      child: child,
    );
  }

  static String _minus(int n) => n < 0 ? '−${-n}' : '$n';
}

class PropertiesPanel extends StatelessWidget {
  const PropertiesPanel();

  @override
  Widget build(BuildContext context) {
    final v = context.s.server;
    final d = ServerDataScope.of(context);
    final w = d.world.value;
    final p = w?.properties;
    final Widget child;
    if (w == null) {
      child = LoadState(error: d.world.error, onRetry: d.reload);
    } else if (p == null) {
      child = MsText.small(w.n == 0 ? v.noSaveYet : v.noProperties, tone: MsTextTone.secondary);
    } else {
      child = MsFacts([
        if (p.motd != null) MsFact(v.motd, p.motd!),
        if (p.maxPlayers != null) MsFact(v.maxPlayers, '${p.maxPlayers}'),
        if (p.pvp != null)
          MsFact(
            v.pvp,
            v.yesNo(p.pvp!),
            child: Align(
              alignment: Alignment.centerLeft,
              child: MsPill(v.yesNo(p.pvp!), tone: p.pvp! ? MsStatusTone.ok : MsStatusTone.neutral),
            ),
          ),
        if (p.whitelist != null)
          MsFact(
            v.whitelist,
            v.onOff(p.whitelist!),
            child: MsRow(
              gap: 8,
              children: [
                MsPill(
                  v.onOff(p.whitelist!),
                  tone: p.whitelist! ? MsStatusTone.ok : MsStatusTone.neutral,
                ),
                if (p.whitelistCount != null)
                  MsText.small(v.names(p.whitelistCount!), tone: MsTextTone.secondary),
              ],
            ),
          ),
        if (p.viewDistance != null) MsFact(v.viewDistance, v.chunks(p.viewDistance!)),
        if (p.simulationDistance != null)
          MsFact(v.simulationDistance, v.chunks(p.simulationDistance!)),
      ]);
    }
    return MsPanel(
      title: v.propsTitle,
      actions: [MsText.small(v.fromProperties, tone: MsTextTone.secondary)],
      foot: [MsText.small(v.propsNote, tone: MsTextTone.secondary)],
      child: child,
    );
  }
}
