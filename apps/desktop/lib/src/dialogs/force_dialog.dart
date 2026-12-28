// Force and play, with double confirmation.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../screens/common.dart';
import '../screens/errors.dart';
import '../screens/start_play.dart';
import '../state/app_state.dart';

/// Double confirmation to take the lock from whoever holds it (live: admin
/// only; stale: anyone). If confirmed it frees the server and goes to the
/// session.
Future<void> showForceDialog(BuildContext context, String id) async {
  final app = AppStateScope.read(context);
  final strings = context.s;
  final s = strings.server;
  final d = strings.dialogs;
  final f = strings.fmt;
  final sp = app.space(id);
  final l = sp?.lock;
  if (sp == null || l == null) return;
  final now = app.now();
  final head = sp.head;
  final friends = (l.info.players.where((p) => p != l.name).length);
  // the version is shown by its time, not by its number
  final headAt = head == null ? null : app.localTime(head.ts);
  // the time with the day if it is not today; «(… ago)» only for today,
  // otherwise it would repeat the day
  final savedAgo = headAt == null || f.otherDay(headAt, now) ? null : f.ago(headAt, now);
  final savedAt = headAt == null ? null : f.clockOn(headAt, now);
  final safe = savedAt == null ? null : d.lastSafeValue(savedAgo, savedAt);
  final first = MsConfirmStep(
    title: l.stale ? s.releaseTitle(sp.name) : s.forceTitle(sp.name),
    step: l.stale ? s.forceStep : s.forceStepAdmin,
    icon: MsIcons.warn,
    cancelLabel: strings.actions.cancel,
    confirmLabel: s.continueLabel,
    body: MsStack(
      children: [
        Row(
          spacing: PixelScope.of(context).d(12),
          children: [
            MsAvatar(l.name),
            Expanded(
              child: RichLine(
                l.stale
                    ? s.releaseBody(l.name, f.duration(now.difference(app.localTime(l.lastBeat))))
                    : s.forceBody(l.name, friends),
              ),
            ),
          ],
        ),
        MsFacts([if (safe != null) MsFact(s.safeOnHub, safe), MsFact(s.risk, s.riskValue(l.name))]),
        MsText(
          l.stale ? s.releaseAdvice(l.name) : s.forceAdvice,
          role: MsTextRole.bodyS,
          tone: MsTextTone.secondary,
        ),
      ],
    ),
  );
  final second = MsConfirmStep(
    title: s.sureTitle,
    step: d.forceStep2,
    icon: MsIcons.warn,
    cancelLabel: s.noWait,
    confirmLabel: s.yesForce,
    confirmIcon: MsIcons.unlock,
    body: MsStack(
      children: [
        RichLine(s.sureBody),
        MsFacts([
          MsFact(l.name, s.disconnected(friends)),
          MsFact(s.mayLose, s.mayLoseValue),
          if (savedAt != null)
            MsFact(s.lastOnHub, savedAgo == null ? savedAt : '$savedAt ($savedAgo)'),
          if (head != null) MsFact(s.then, d.thenValue(sp.name)),
        ]),
      ],
    ),
  );
  final ok = await showMsConfirm(context: context, steps: [first, second]);
  if (!ok || !context.mounted) return;
  try {
    await startPlay(app, id, force: true, expect: l);
  } on Object catch (e) {
    if (context.mounted) {
      toast(context, s.forceFailed, detail: errorText(strings, e), error: true);
    }
  }
}
