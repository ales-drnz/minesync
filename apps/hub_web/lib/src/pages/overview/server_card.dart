// Server card in the Overview: picture, name, version, loader and mods; below, the lock state with who is playing and for how long, or
// the last save, or the stale lock.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show LockBadge, LockView, worldFacts;

import '../../l10n/l10n.dart';
import '../../router.dart';
import '../../state/hub_state.dart';
import '../../widgets/page.dart';

class ServerCard extends StatelessWidget {
  const ServerCard({super.key, required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final sp = space;
    final c = MsTheme.colorsOf(context);
    final view = LockView.of(sp, me: HubStateScope.of(context).me);
    return MsSlab(
      colors: view.slab(c),
      semanticLabel: s.overview.openServer(sp.name),
      onPressed: () => context.go(HubRoutes.server(sp.id)),
      child: MsStack(
        gap: 12,
        children: [
          Row(
            spacing: PixelScope.of(context).d(16),
            children: [
              SpaceIcon(id: sp.id),
              Expanded(
                child: MsStack(
                  gap: 4,
                  children: [
                    MsText(sp.name, role: MsTextRole.titleM, fitWords: true),
                    MsText(
                      worldFacts(s, sp).join(', '),
                      role: MsTextRole.bodyS,
                      tone: MsTextTone.secondary,
                    ),
                  ],
                ),
              ),
            ],
          ),
          Ticking(builder: (context) => _LockPart(space: sp)),
        ],
      ),
    );
  }
}

class _LockPart extends StatelessWidget {
  const _LockPart({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final o = s.overview;
    final f = s.fmt;
    final sp = space;
    final l = sp.lock;
    final now = app.now();
    final head = sp.head;
    final view = LockView.of(sp, me: app.me);
    MsText small(String text) => MsText(text, role: MsTextRole.bodyS, tone: MsTextTone.secondary);
    return MsStack(
      gap: 8,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LockBadge(view),
        ...switch (view) {
          LockView.playing || LockView.mine || LockView.uploading => [
            small(o.online(l!.info.players.length)),
            MsText.rich(
              [
                MsSpan(o.openSince),
                MsSpan(
                  f.duration(now.difference(app.localTime(l.since))) +
                      (head == null ? '' : o.lastSave(f.ago(app.localTime(head.ts), now))),
                  strong: true,
                ),
              ],
              role: MsTextRole.bodyS,
              tone: MsTextTone.secondary,
            ),
            if (l.info.players.isNotEmpty) ...[
              ExcludeSemantics(child: MsAvatars(l.info.players)),
              small(f.names(l.info.players)),
            ],
          ],
          LockView.stale => [
            small(
              o.staleText(
                l!.name,
                l.lastBeat <= 0 ? null : f.duration(now.difference(app.localTime(l.lastBeat))),
              ),
            ),
          ],
          LockView.free => [
            if (head == null)
              small(o.neverSaved)
            else ...[
              small(o.lastSaved),
              small(
                [
                  head.author,
                  f.when(app.localTime(head.ts), now),
                  f.size(head.stats.size),
                ].join(', '),
              ),
            ],
          ],
        },
      ],
    );
  }
}
