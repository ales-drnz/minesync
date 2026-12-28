// Before taking a server from someone, or freeing it.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'lock.dart';
import 'scope.dart';

/// Asks twice before the reader takes [space] from its holder and hosts it: a
/// live server, which only an admin may take, or one that does not respond. True
/// if both are confirmed; false without a lock.
Future<bool> confirmForcePlay(BuildContext context, SpaceSummary space) async {
  final l = space.lock;
  if (l == null) return false;
  final v = context.views;
  final s = v.strings.takeover;
  final others = l.info.players.where((p) => p != l.name).length;
  final uploading = l.info.action == 'push';
  final head = space.head;
  final saved = head == null ? null : v.clock(head.ts);
  return showMsConfirm(
    context: context,
    steps: [
      MsConfirmStep(
        icon: MsIcons.unlock,
        tone: MsDialogTone.warn,
        step: s.step(1, 2, admin: !l.stale),
        title: s.forceTitle(space.name),
        cancelLabel: v.strings.actions.cancel,
        confirmLabel: s.next,
        body: MsStack(
          children: [
            Builder(
              builder: (context) => Row(
                spacing: PixelScope.of(context).d(12),
                children: [
                  MsAvatar(l.name, decorative: true),
                  Expanded(
                    child: MsText.rich(
                      richSpans(
                        l.stale
                            ? s.forceStale(l.name, l.lastBeat <= 0 ? null : v.since(l.lastBeat))
                            : s.forceLive(l.name, others, uploading: uploading),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            MsFacts([
              if (saved != null)
                MsFact(v.strings.lock.safeOnHub, s.safeUpTo(saved.at, ago: saved.ago)),
              MsFact(s.risk, s.riskOf(l.name, uploading: uploading)),
            ]),
            MsText(
              l.stale ? s.waitFirst(l.name) : s.contactFirst(l.name),
              role: MsTextRole.bodyS,
              tone: MsTextTone.secondary,
            ),
          ],
        ),
      ),
      MsConfirmStep(
        icon: MsIcons.unlock,
        step: s.step(2, 2),
        title: s.forcePlayTitle,
        cancelLabel: s.dontForce,
        confirmLabel: s.forcePlay,
        body: MsStack(
          children: [
            MsText(s.cannotUndo),
            MsFacts([
              MsFact(l.name, s.disconnected(others, uploading: uploading)),
              MsFact(s.mayLose, s.mayLoseWhat(uploading: uploading)),
              if (saved != null) ...[
                MsFact(s.lastOnHub, saved.ago == null ? saved.at : '${saved.at} (${saved.ago})'),
                MsFact(s.then, s.restartsHere(space.name)),
              ],
            ]),
          ],
        ),
      ),
    ],
  );
}

/// Asks twice before an admin frees [space] from a live holder, without taking
/// it.
Future<bool> confirmForceRelease(BuildContext context, SpaceSummary space) async {
  final l = space.lock;
  if (l == null) return false;
  final v = context.views;
  final s = v.strings.takeover;
  return showMsConfirm(
    context: context,
    steps: [
      MsConfirmStep(
        icon: MsIcons.unlock,
        tone: MsDialogTone.warn,
        step: s.step(1, 2, admin: true),
        title: s.forceReleaseTitle(space.name),
        cancelLabel: v.strings.actions.cancel,
        confirmLabel: s.next,
        body: MsText(
          s.forceReleaseBody(l.name, l.info.players.length, uploading: l.info.action == 'push'),
        ),
      ),
      MsConfirmStep(
        icon: MsIcons.unlock,
        step: s.step(2, 2),
        title: s.forceReleaseSure,
        cancelLabel: s.dontForce,
        confirmLabel: s.forceRelease,
        body: MsText(s.forceReleaseThen(l.name)),
      ),
    ],
  );
}

/// Asks once before anyone frees [space] from a holder who does not respond.
Future<bool> confirmRelease(BuildContext context, SpaceSummary space, {Me? me}) async {
  if (space.lock == null) return false;
  final v = context.views;
  final s = v.strings.takeover;
  final who = LockView.holderOf(space, me);
  return showMsConfirm(
    context: context,
    steps: [
      MsConfirmStep(
        icon: MsIcons.unlock,
        tone: MsDialogTone.warn,
        title: s.releaseTitle(who),
        cancelLabel: v.strings.actions.cancel,
        confirmLabel: s.release,
        body: MsText(s.releaseBody(who)),
      ),
    ],
  );
}
