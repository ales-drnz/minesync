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
      child = MsText(v.noSaveYet, tone: MsTextTone.secondary);
    } else if (w.level == null) {
      child = MsText(v.noLevel, tone: MsTextTone.secondary);
    } else {
      final lv = w.level!;
      final version = [
        lv.version ?? w.chip.mcVersion,
        if (w.chip.loader case final lo?) s.world.loader(lo.name),
      ].nonNulls.toList();
      child = MsFacts([
        if (lv.name != null) MsFact(v.worldName, lv.name!),
        if (version.isNotEmpty) MsFact(v.worldVersion, version.join(', ')),
        if (lv.difficulty != null)
          MsFact(
            v.difficulty,
            [
              v.difficultyName(lv.difficulty!),
              if (lv.hardcore != null) '(${v.hardcore(lv.hardcore!)})',
            ].join(' '),
          ),
        if (lv.gameMode != null) MsFact(v.gameMode, v.gameModeName(lv.gameMode!)),
        if (lv.day != null)
          MsFact(
            v.worldTime,
            v.dayLine(s.fmt.number(lv.day!), lv.timeTicks == null ? null : lv.timeTicks! ~/ 72000),
          ),
        if (lv.spawn case final p?)
          MsFact(v.spawn, 'X ${_minus(p.x)}, Y ${_minus(p.y)}, Z ${_minus(p.z)}', mono: true),
        if (lv.seed != null)
          MsFact.widget(v.seed, CopyValue(value: lv.seed!, copyLabel: v.copySeed)),
      ]);
    }
    return MsStack(
      children: [
        MsSectionHead(
          v.worldTitle,
          trailing: w == null || w.n == 0
              ? null
              : MsText(v.fromLevel(f.gen(w.n)), role: MsTextRole.bodyS, tone: MsTextTone.secondary),
        ),
        child,
      ],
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
      child = MsText(w.n == 0 ? v.noSaveYet : v.noProperties, tone: MsTextTone.secondary);
    } else {
      child = MsFacts([
        if (p.motd != null) MsFact(v.motd, p.motd!),
        if (p.maxPlayers != null) MsFact(v.maxPlayers, '${p.maxPlayers}'),
        if (p.pvp != null) MsFact(v.pvp, v.yesNo(p.pvp!)),
        if (p.whitelist != null)
          MsFact(
            v.whitelist,
            [
              v.onOff(p.whitelist!),
              if (p.whitelistCount != null) v.names(p.whitelistCount!),
            ].join(', '),
          ),
        if (p.viewDistance != null) MsFact(v.viewDistance, v.chunks(p.viewDistance!)),
        if (p.simulationDistance != null)
          MsFact(v.simulationDistance, v.chunks(p.simulationDistance!)),
      ]);
    }
    return MsStack(
      children: [
        MsSectionHead(
          v.propsTitle,
          trailing: MsText(v.fromProperties, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
        ),
        child,
        MsText(v.propsNote, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
      ],
    );
  }
}
