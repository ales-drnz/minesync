// Rules and space taken on the hub.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../router.dart';
import '../../../state/hub_state.dart';
import '../server_data.dart';
import '../widgets/load_state.dart';
import 'overview_tab.dart';

/// Retention rules and space used.
class SpacePanel extends StatelessWidget {
  const SpacePanel({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final v = s.server;
    final f = s.fmt;
    final d = ServerDataScope.of(context);
    final det = d.details.value;
    final disk = app.hub?.disk;
    final Widget body;
    if (det == null) {
      body = LoadState(error: d.details.error, onRetry: d.reload);
    } else {
      final rules = det.settings?.history ?? const HistorySettings();
      final global = det.inherited?.history ?? const HistorySettings();
      final own = (det.overrides['history'] as Map<String, Object?>?)?.isNotEmpty ?? false;
      final u = det.usage;
      final used = disk == null || disk.total <= 0 ? 0.0 : (disk.total - disk.free) / disk.total;
      final low = disk != null && disk.free < disk.minFree * 2;
      body = MsStack(
        gap: 16,
        children: [
          MsStack(
            gap: 8,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MsText.label(v.keepTitle, tone: MsTextTone.secondary),
              MsText.small(sentence(v.history.rules(rules))),
              MsText.small(
                own
                    ? v.ownRules(space.name, global.keepLast, global.keepHours, global.keepDays)
                    : v.hubRules,
                tone: MsTextTone.secondary,
              ),
            ],
          ),
          // a single list: the terms sit in the same column
          if (u != null || (disk != null && disk.total > 0))
            MsFacts([
              if (u != null) ...[
                MsFact(
                  v.versionsKept,
                  u.oldest == null
                      ? '${u.generations}'
                      : v.versionsRange(u.generations, f.gen(u.oldest!), f.gen(space.headN)),
                ),
                MsFact(v.spaceOf(space.name), f.size(u.logical)),
              ],
              if (disk != null && disk.total > 0)
                MsFact(v.hubFree, s.overview.diskFreeOf(f.size(disk.free), f.size(disk.total))),
            ]),
          if (disk != null && disk.total > 0)
            MsStack(
              gap: 8,
              children: [
                MsProgress(
                  value: used,
                  thin: true,
                  tone: low ? MsProgressTone.warn : MsProgressTone.accent,
                  semanticLabel: v.hubDiskBar,
                ),
                MsText.small(
                  v.diskUsed(f.percentSpaced(used), f.size(disk.minFree)),
                  tone: MsTextTone.secondary,
                ),
              ],
            ),
        ],
      );
    }
    return MsPanel(
      title: v.spaceTitle,
      actions: [if (!app.isAdmin) MsChip(v.readOnly, icon: const MsIcon(MsIcons.lock))],
      foot: [
        if (app.isAdmin)
          MsButton(
            label: v.editRules,
            size: MsButtonSize.sm,
            variant: MsButtonVariant.ghost,
            icon: const MsIcon(MsIcons.gear),
            onPressed: () => context.go(HubRoutes.server(space.id, ServerTab.admin)),
          )
        else
          MsText.small(v.adminChanges, tone: MsTextTone.secondary),
      ],
      child: body,
    );
  }
}
