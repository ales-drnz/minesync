// Main panel of the server page: free, in use by someone else, stale, or ours,
// and the outcome of the last operation.

import 'package:flutter/widgets.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show LockBadge, LockView, joinAddresses;

import '../../dialogs/force_dialog.dart';
import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';
import '../errors.dart';
import '../start_play.dart';

/// Slab of the server state: a title and a line of text, and beside them (below
/// when there is no room) a short piece of information ([value]), the secondary
/// button and the main one. All states have the same shape: when the state
/// changes the content below does not jump.
class _PlayFrame extends StatelessWidget {
  const _PlayFrame({
    required this.tone,
    required this.label,
    required this.title,
    required this.text,
    this.value,
    this.isAddress = false,
    this.secondary,
    this.primary,
  });
  final MsTone tone;
  final String label;
  final Widget title;
  final String text;
  final String? value;

  /// [value] is the address to join.
  final bool isAddress;
  final Widget? secondary;
  final Widget? primary;

  @override
  Widget build(BuildContext context) {
    final left = MsStack(
      gap: 4,
      children: [
        title,
        MsText(text, tone: MsTextTone.secondary),
      ],
    );
    final right = [
      if (value != null)
        MsText(
          value!,
          role: isAddress ? MsTextRole.address : MsTextRole.bodyS,
          tone: isAddress ? MsTextTone.primary : MsTextTone.secondary,
        ),
      ?secondary,
      ?primary,
    ];
    return MsSlab(
      colors: MsSlabColors.of(MsTheme.colorsOf(context), tone),
      semanticLabel: label,
      child: right.isEmpty
          ? left
          : MsSplitRow(
              start: left,
              end: MsWrap(gap: 12, children: right),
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
      tone: MsTone.free,
      label: strings.actions.play,
      title: MsWrap(
        gap: 12,
        children: [
          MsText(s.freeTitle, role: MsTextRole.titleL, fitWords: true),
          const LockBadge(LockView.free),
        ],
      ),
      text: s.freeText(space.name),
      value: value,
      primary: MsKey(
        label: strings.actions.play,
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
      tone: MsTone.play,
      label: s.playingTitle(l.name),
      title: MsWrap(
        gap: 12,
        children: [
          MsAvatar(l.name),
          MsText(s.playingTitle(l.name), role: MsTextRole.titleL, fitWords: true),
        ],
      ),
      text: s.playingText(since, l.info.players.length),
      value: address,
      isAddress: true,
      secondary: address == null
          ? null
          : MsButton(
              label: strings.actions.copy,
              // as tall as the main action beside it
              size: MsButtonSize.large,
              icon: MsIcons.copy,
              semanticLabel: s.copyAddressLabel(address),
              onPressed: () => copyText(context, address, done: strings.actions.copied),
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
      tone: MsTone.play,
      label: s.savingTitle(l.name),
      title: MsWrap(
        gap: 12,
        children: [
          MsAvatar(l.name),
          MsText(s.savingTitle(l.name), role: MsTextRole.titleL, fitWords: true),
        ],
      ),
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
      size: MsButtonSize.large,
      variant: on ? MsButtonVariant.tonal : MsButtonVariant.primary,
      icon: on ? MsIcons.check : MsIcons.bell,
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
        tone: MsTone.stale,
        label: s.staleMineTitle,
        title: MsText(s.staleMineTitle, role: MsTextRole.titleL, fitWords: true),
        text: s.staleMineText,
        value: s.lastSignal(f.ago(beat, now)),
        // warm: resumes an interrupted session, not a normal Play
        primary: MsKey(
          label: s.resume,
          warm: true,
          onPressed: app.connection == Connection.online
              ? () => startPlay(app, space.id, force: true, expect: l)
              : null,
        ),
      );
    }
    // what is safe and what is not is in the «Where the world is» panel
    return _PlayFrame(
      tone: MsTone.stale,
      label: s.staleTitle(l.name),
      title: MsText(s.staleTitle(l.name), role: MsTextRole.titleL, fitWords: true),
      text: s.staleText(f.clockOn(beat, now), f.otherDay(beat, now) ? null : f.ago(beat, now)),
      secondary: MsButton(
        label: s.wait(l.name),
        size: MsButtonSize.large,
        variant: MsButtonVariant.text,
        icon: MsIcons.clock,
        onPressed: () async {
          await app.setNotifyWhenFree(space.id, true);
          if (context.mounted) toast(context, s.willNotify);
        },
      ),
      primary: MsButton(
        label: s.forcePlay,
        variant: MsButtonVariant.danger,
        size: MsButtonSize.large,
        icon: MsIcons.unlock,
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
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(s.worldWhere),
        MsStack(
          gap: 8,
          children: [
            MsFacts([
              MsFact(s.safeOnHub, s.safeValue(head.n, head.author, saved)),
              MsFact(s.maybeOnly(l.name), s.maybeValue(saved)),
            ]),
            MsText(
              s.staleAdvice(l.name, head.n),
              role: MsTextRole.bodyS,
              tone: MsTextTone.secondary,
            ),
          ],
        ),
      ],
    );
  }
}

class MinePanel extends StatelessWidget {
  const MinePanel({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final s = context.s.server;
    return _PlayFrame(
      tone: MsTone.play,
      label: s.mineTitle,
      title: MsText(s.mineTitle, role: MsTextRole.titleL, fitWords: true),
      text: s.mineText,
    );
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
      variant: MsButtonVariant.text,
      onPressed: state.clearOutcome,
    );
    final o = state.outcome!;
    return switch (o) {
      PullDone(:final result) => MsAlert(
        tone: MsTone.free,
        title: s.pulledTitle(result.n),
        text: [
          s.pulledText(result.written, result.deleted),
          if (result.backup != null) s.backupText(result.backup!),
        ].join(' '),
        actions: [close],
      ),
      PushDone(:final result) => MsAlert(
        tone: MsTone.free,
        title: result.generation == null ? s.nothingToPush : s.pushedTitle(result.generation!.n),
        text: result.kept.isEmpty ? null : s.keptText(result.kept.length, result.kept.first),
        actions: [close],
      ),
      VerifyDone(:final files, :final diff) =>
        diff.isEmpty
            ? MsAlert(
                tone: MsTone.free,
                title: s.verifyOkTitle,
                text: s.verifyOkText(files),
                actions: [close],
              )
            : MsAlert(
                tone: MsTone.stale,
                title: s.verifyDiffTitle,
                text: s.verifyDiffText(diff.changed.length, diff.removed.length, diff.added.length),
                actions: [close],
              ),
      OpFailed(:final error)
          when error is SyncException && error.kind == SyncErrorKind.dirtyLocal =>
        MsAlert(
          tone: MsTone.stale,
          title: s.dirtyTitle,
          text: s.dirtyText(
            diverged: error.diverged,
            changed: error.changed.length,
            removed: error.removed.length,
          ),
          actions: [
            close,
            if (error.diverged)
              MsButton(label: s.downloadAnyway, onPressed: () => state.pull(discardLocal: true))
            else
              MsButton(
                label: s.uploadMine,
                variant: MsButtonVariant.primary,
                size: MsButtonSize.medium,
                onPressed: state.push,
              ),
          ],
        ),
      OpFailed(:final op, :final error) => MsAlert(
        tone: MsTone.error,
        title: s.failedTitle(SyncOpName.values[op.index]),
        text: errorText(strings, error),
        actions: [close],
      ),
    };
  }
}
