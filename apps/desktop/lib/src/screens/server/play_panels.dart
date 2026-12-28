// Main panel of the server page: free, in use by someone else, stale, or ours,
// and the outcome of the last operation.

import 'package:flutter/widgets.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../dialogs/force_dialog.dart';
import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';
import '../common.dart';
import '../errors.dart';
import '../start_play.dart';

/// Raised panel of the server state, compact like a setting row: on the
/// left a title and a line of text, on the right a short piece of
/// information ([value]), the secondary button and the main one, with the
/// same margin above, below and on the right. All states have the same
/// shape: when the state changes the content below does not jump.
class _PlayFrame extends StatelessWidget {
  const _PlayFrame({
    required this.label,
    required this.title,
    required this.text,
    this.value,
    this.monoValue = false,
    this.secondary,
    this.primary,
  });
  final String label;
  final Widget title;
  final String text;
  final String? value;

  /// [value] in monospace (an address).
  final bool monoValue;
  final Widget? secondary;
  final Widget? primary;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final left = MsStack(
      gap: 4,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        MsText(text, tone: MsTextTone.secondary),
      ],
    );
    final right = MsRow(
      gap: 12,
      wrap: false,
      children: [
        if (value != null)
          monoValue
              ? MsText.mono(value!, weight: 700)
              : MsText.small(value!, tone: MsTextTone.secondary),
        ?secondary,
        ?primary,
      ],
    );
    return MsPanel(
      raised: true,
      semanticLabel: label,
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth < g.d(720)
            ? MsStack(
                gap: 12,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [left, right],
              )
            : Row(
                children: [
                  Expanded(child: left),
                  SizedBox(width: g.d(24)),
                  right,
                ],
              ),
      ),
    );
  }
}

class FreePanel extends StatelessWidget {
  const FreePanel({required this.space, required this.state, required this.online});
  final SpaceSummary space;
  final SpaceState state;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final head = space.head;
    final pending = state.pending;
    // what happens when pressing Play when there is something to wait for,
    // otherwise the last save
    final value = !state.linked && head != null
        ? s.firstDownload(strings.fmt.size(head.stats.size))
        : pending != null
        ? s.toDownload(pending.files)
        : head != null
        ? '${s.lastSave}: ${s.lastSaveValue(head.author, strings.fmt.ago(app.localTime(head.ts), app.now()))}'
        : null;
    return _PlayFrame(
      label: strings.actions.play,
      title: MsRow(gap: 12, children: [MsText.h3(s.freeTitle), lockBadge(context, space)]),
      text: s.freeText(space.name),
      value: value,
      primary: MsButton(
        label: strings.actions.play,
        variant: MsButtonVariant.primary,
        size: MsButtonSize.lg,
        icon: const MsIcon(MsIcons.play),
        onPressed: online ? () => startPlay(app, state.id) : null,
      ),
    );
  }
}

class OtherPanel extends StatelessWidget {
  const OtherPanel({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final l = space.lock!;
    final since = strings.fmt.duration(app.now().difference(app.localTime(l.since)));
    // the address to join (fixed with DNS, otherwise the host's IP) on the
    // right with «Copy»; forcing (admin) is in the «More» menu
    final addrs = joinAddresses(space);
    final address = addrs.fixed ?? addrs.direct;
    return _PlayFrame(
      label: s.playingTitle(l.name),
      title: MsRow(gap: 12, children: [MsAvatar(l.name), MsText.h3(s.playingTitle(l.name))]),
      text: s.playingText(since, l.info.players.length),
      value: address,
      monoValue: true,
      secondary: address == null
          ? null
          : MsButton(
              label: strings.actions.copy,
              // as tall as the main action beside it
              size: MsButtonSize.lg,
              icon: const MsIcon(MsIcons.copy),
              semanticLabel: s.copyAddressLabel(address),
              onPressed: () => copyText(context, address, strings.actions.copied),
            ),
      primary: _NotifyButton(space: space.id),
    );
  }
}

/// Someone is only uploading from the app: nobody to join, it frees up soon.
class SavingPanel extends StatelessWidget {
  const SavingPanel({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final l = space.lock!;
    return _PlayFrame(
      label: s.savingTitle(l.name),
      title: MsRow(gap: 12, children: [MsAvatar(l.name), MsText.h3(s.savingTitle(l.name))]),
      text: s.savingText(strings.fmt.duration(app.now().difference(app.localTime(l.since)))),
      primary: _NotifyButton(space: space.id),
    );
  }
}

/// «Notify me» when the server is free, on or off.
class _NotifyButton extends StatelessWidget {
  const _NotifyButton({required this.space});
  final String space;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.server;
    final on = app.notifyWhenFree(space);
    return MsButton(
      label: on ? s.notifyOn : s.notifyMe,
      size: MsButtonSize.lg,
      variant: on ? MsButtonVariant.secondary : MsButtonVariant.primary,
      icon: MsIcon(on ? MsIcons.check : MsIcons.bell),
      onPressed: () => app.setNotifyWhenFree(space, !on),
    );
  }
}

class StalePanel extends StatelessWidget {
  const StalePanel({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final f = strings.fmt;
    final l = space.lock!;
    final now = app.now();
    final beat = app.localTime(l.lastBeat);
    // the hung session is one's own (MineSync closed while hosting): resume
    // without the confirmations for forcing someone else
    if (app.me != null && l.memberId == app.me!.id) {
      return _PlayFrame(
        label: s.staleMineTitle,
        title: MsText.h3(s.staleMineTitle),
        text: s.staleMineText,
        value: s.lastSignal(f.ago(beat, now)),
        // yellow: resumes an interrupted session, not a normal Play
        primary: MsButton(
          label: s.resume,
          variant: MsButtonVariant.warn,
          size: MsButtonSize.lg,
          icon: const MsIcon(MsIcons.play),
          onPressed: app.connection == Connection.online
              ? () => startPlay(app, space.id, force: true, expect: l)
              : null,
        ),
      );
    }
    // what is safe and what is not is in the «Where the world is» panel
    return _PlayFrame(
      label: s.staleTitle(l.name),
      title: MsText.h3(s.staleTitle(l.name)),
      text: s.staleText(f.clockOn(beat, now), f.otherDay(beat, now) ? null : f.ago(beat, now)),
      secondary: MsButton(
        label: s.wait(l.name),
        size: MsButtonSize.lg,
        variant: MsButtonVariant.ghost,
        icon: const MsIcon(MsIcons.clock),
        onPressed: () async {
          await app.setNotifyWhenFree(space.id, true);
          if (context.mounted) toast(context, s.willNotify, tone: MsToastTone.info);
        },
      ),
      primary: MsButton(
        label: s.forcePlay,
        variant: MsButtonVariant.danger,
        size: MsButtonSize.lg,
        icon: const MsIcon(MsIcons.unlock),
        onPressed: app.connection == Connection.online
            ? () => showForceDialog(context, space.id)
            : null,
      ),
    );
  }
}

/// Under the panel of a server that does not respond: what is on the hub
/// and what may be only on the PC of whoever was hosting.
class WorldWhere extends StatelessWidget {
  const WorldWhere({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final f = strings.fmt;
    final l = space.lock!;
    final head = space.head!;
    final saved = f.clockOn(app.localTime(head.ts), app.now());
    return MsPanel(
      title: s.worldWhere,
      child: MsStack(
        gap: 8,
        children: [
          MsFacts([
            MsFact(s.safeOnHub, s.safeValue(head.n, head.author, saved)),
            MsFact(s.maybeOnly(l.name), s.maybeValue(saved)),
          ]),
          MsText.small(s.staleAdvice(l.name, head.n), tone: MsTextTone.secondary),
        ],
      ),
    );
  }
}

class MinePanel extends StatelessWidget {
  const MinePanel({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final s = context.s.server;
    return _PlayFrame(label: s.mineTitle, title: MsText.h3(s.mineTitle), text: s.mineText);
  }
}

/// Outcome of the last operation, until it is dismissed.
class OutcomeAlert extends StatelessWidget {
  const OutcomeAlert({required this.state});
  final SpaceState state;

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    final s = strings.server;
    final close = MsButton(
      label: strings.actions.close,
      variant: MsButtonVariant.ghost,
      size: MsButtonSize.sm,
      onPressed: state.clearOutcome,
    );
    final o = state.outcome!;
    return switch (o) {
      PullDone(:final result) => MsAlert(
        tone: MsAlertTone.ok,
        title: s.pulledTitle(result.n),
        text: [
          s.pulledText(result.written, result.deleted),
          if (result.backup != null) s.backupText(result.backup!),
        ].join(' '),
        actions: [close],
      ),
      PushDone(:final result) => MsAlert(
        tone: MsAlertTone.ok,
        title: result.generation == null ? s.nothingToPush : s.pushedTitle(result.generation!.n),
        text: result.kept.isEmpty ? null : s.keptText(result.kept.length, result.kept.first),
        actions: [close],
      ),
      VerifyDone(:final files, :final diff) =>
        diff.isEmpty
            ? MsAlert(
                tone: MsAlertTone.ok,
                title: s.verifyOkTitle,
                text: s.verifyOkText(files),
                actions: [close],
              )
            : MsAlert(
                tone: MsAlertTone.warn,
                title: s.verifyDiffTitle,
                text: s.verifyDiffText(diff.changed.length, diff.removed.length, diff.added.length),
                actions: [close],
              ),
      OpFailed(:final error)
          when error is SyncException && error.kind == SyncErrorKind.dirtyLocal =>
        MsAlert(
          tone: MsAlertTone.warn,
          title: s.dirtyTitle,
          text: s.dirtyText(
            diverged: error.diverged,
            changed: error.changed.length,
            removed: error.removed.length,
          ),
          actions: [
            close,
            if (error.diverged)
              MsButton(
                label: s.downloadAnyway,
                size: MsButtonSize.sm,
                onPressed: () => state.pull(discardLocal: true),
              )
            else
              MsButton(
                label: s.uploadMine,
                variant: MsButtonVariant.primary,
                size: MsButtonSize.sm,
                onPressed: state.push,
              ),
          ],
        ),
      OpFailed(:final op, :final error) => MsAlert(
        tone: MsAlertTone.err,
        title: s.failedTitle(SyncOpName.values[op.index]),
        text: errorText(strings, error),
        actions: [close],
      ),
    };
  }
}
