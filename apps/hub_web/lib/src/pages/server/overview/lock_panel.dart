// Session and address: live lock, players, fixed address and direct IP to copy,
// port test, forced release.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shell/feedback.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/lock_view.dart';
import '../widgets/copy_value.dart';

/// Game port when the host does not declare it.
const defaultGamePort = 25565;

/// Session and address: lock state with the actions.
class LockPanel extends StatefulWidget {
  const LockPanel({super.key, required this.space});
  final SpaceSummary space;

  @override
  State<LockPanel> createState() => _LockPanelState();
}

class _LockPanelState extends State<LockPanel> {
  /// Outcome of «Try again» until the live summary overrides it.
  PortCheck? _port;
  int? _portSince;
  bool _testing = false;
  bool _releasing = false;

  SpaceSummary get sp => widget.space;

  @override
  void didUpdateWidget(LockPanel old) {
    super.didUpdateWidget(old);
    // new session: the local outcome no longer applies
    if (sp.lock?.since != _portSince) _port = null;
  }

  Future<void> _retest() async {
    final app = HubStateScope.read(context);
    setState(() => _testing = true);
    try {
      final p = await app.api.portCheck(sp.id);
      if (!mounted) return;
      setState(() {
        _port = p;
        _portSince = sp.lock?.since;
      });
    } on Object catch (e) {
      if (mounted) {
        // the hub's expected refusals are gentle notices, as in the app
        final expected = e is ApiError ? context.s.port.refused(e.code) : null;
        expected == null
            ? toastError(context, e)
            : toast(context, expected, tone: MsToastTone.warn);
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _release({required bool stale}) async {
    final s = context.s;
    final v = s.server;
    final l = sp.lock!;
    final bool ok;
    if (stale) {
      ok = await _confirmOnce(
        context,
        title: v.releaseStaleTitle(l.name),
        body: MsText(v.releaseStaleBody(l.name, s.fmt.gen(sp.headN))),
        confirm: v.releaseStale,
      );
    } else {
      ok = await showMsTwoStepConfirm(
        context: context,
        first: MsConfirmStep(
          title: v.forceTitle(sp.name),
          body: MsText(v.forceBody1(l.name, l.info.players.length)),
          cancelLabel: s.actions.cancel,
          confirmLabel: v.forceContinue,
          step: v.step(1, 2),
          icon: const MsIcon(MsIcons.warn),
        ),
        second: MsConfirmStep(
          title: v.forceTitle2,
          body: MsText(v.forceBody2(l.name, s.fmt.gen(sp.headN))),
          cancelLabel: s.actions.cancel,
          confirmLabel: v.forceRelease,
          step: v.step(2, 2),
          icon: const MsIcon(MsIcons.unlock),
        ),
      );
    }
    if (!ok || !mounted) return;
    final app = HubStateScope.read(context);
    setState(() => _releasing = true);
    try {
      await app.api.forceReleaseLock(sp.id, expect: l);
      if (!mounted) return;
      toast(context, v.released(sp.name));
      await app.refreshSpaces();
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    } finally {
      if (mounted) setState(() => _releasing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final v = s.server;
    final f = s.fmt;
    final view = lockViewOf(sp);
    final l = sp.lock;
    final now = app.now();
    final foot = <Widget>[
      if (view == LockView.play && app.isAdmin)
        _footRow(
          MsButton(
            label: v.forceRelease,
            variant: MsButtonVariant.danger,
            icon: const MsIcon(MsIcons.unlock),
            loading: _releasing,
            onPressed: _releasing ? null : () => _release(stale: false),
          ),
          v.forceAdminNote(l!.name),
        ),
      if (view == LockView.play && !app.isAdmin)
        _footRow(
          MsButton(
            label: v.forceRelease,
            variant: MsButtonVariant.danger,
            icon: const MsIcon(MsIcons.unlock),
            onPressed: null,
          ),
          v.forceMemberNote(l!.name),
        ),
      if (view == LockView.stale)
        _footRow(
          MsButton(
            label: v.releaseStale,
            variant: MsButtonVariant.primary,
            icon: const MsIcon(MsIcons.unlock),
            loading: _releasing,
            onPressed: _releasing ? null : () => _release(stale: true),
          ),
          v.releaseStaleNote,
        ),
    ];
    final Widget body = switch (view) {
      LockView.play => _playing(context, l!, now),
      LockView.stale => MsStack(
        gap: 16,
        children: [
          MsRow(
            gap: 12,
            children: [
              MsLock(label: s.lock.stale, state: MsLockState.stale, meta: l!.name, big: true),
              MsText.small(
                v.staleSince(
                  l.lastBeat <= 0 ? null : f.duration(now.difference(app.localTime(l.lastBeat))),
                ),
                tone: MsTextTone.secondary,
              ),
            ],
          ),
          MsAlert(
            tone: MsAlertTone.warn,
            title: v.staleTitle(l.name),
            text: v.staleText(
              f.gen(sp.headN),
              sp.head == null ? null : f.clockOn(app.localTime(sp.head!.ts), now),
              l.name,
            ),
          ),
        ],
      ),
      LockView.free => MsStack(
        gap: 16,
        children: [
          MsRow(
            gap: 12,
            children: [
              MsLock(label: s.lock.free, big: true),
              MsText.small(_lastSession(context, now), tone: MsTextTone.secondary),
            ],
          ),
          MsSlot(
            child: MsText.rich([
              MsSpan(v.freeHowTo1),
              MsSpan(s.actions.play, strong: true),
              MsSpan(v.freeHowTo2(sp.dnsName)),
            ], kind: MsTextKind.small),
          ),
        ],
      ),
    };
    return MsPanel(title: v.lockTitle, semanticLabel: v.lockTitle, foot: foot, child: body);
  }

  // note on the left, action on the right as in the app feet
  Widget _footRow(Widget button, String note) => Row(
    children: [
      Expanded(child: MsText.small(note, tone: MsTextTone.secondary)),
      const PixelGap(16, 0),
      button,
    ],
  );

  String _lastSession(BuildContext context, DateTime now) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final last = sp.lastSession;
    if (last == null) return s.server.nobodyHosts;
    final start = app.localTime(last.start);
    final end = last.end == null ? null : s.fmt.clock(app.localTime(last.end!));
    return s.server.lastSession(last.name, s.fmt.when(start, now), end);
  }

  Widget _playing(BuildContext context, LockHolder l, DateTime now) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final v = s.server;
    final f = s.fmt;
    final head = sp.head;
    final players = l.info.players;
    final push = l.info.action == 'push';
    final port = l.info.port ?? defaultGamePort;
    final check = _port ?? l.portCheck;
    final ip = l.ip;
    return MsStack(
      gap: 16,
      children: [
        MsRow(
          gap: 12,
          children: [
            MsLock(
              label: push ? s.lock.saving : s.lock.playing,
              state: MsLockState.play,
              meta: l.name,
              big: true,
            ),
            MsText.rich(
              [
                MsSpan(push ? v.pushSince : v.sessionSince),
                MsSpan(f.duration(now.difference(app.localTime(l.since))), strong: true),
                if (head != null) MsSpan(s.overview.lastSave(f.ago(app.localTime(head.ts), now))),
              ],
              kind: MsTextKind.small,
              tone: MsTextTone.secondary,
            ),
          ],
        ),
        if (players.isNotEmpty)
          MsRow(
            gap: 8,
            children: [
              MsAvatarStack(names: players, size: MsAvatarSize.small),
              MsText.rich([
                MsSpan(v.onlineList(players.length), strong: true),
                MsSpan(' ${players.map((p) => p == l.name ? v.host(p) : p).join(', ')}'),
              ], kind: MsTextKind.small),
            ],
          ),
        // each address in its own box with «Copy» beside it, as in the app: no
        // big box around
        if (!push && (sp.dnsName != null || ip != null))
          MsStack(
            gap: 12,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MsText.label(v.joinOn, tone: MsTextTone.secondary),
              if (sp.dnsName != null)
                MsStack(
                  gap: 4,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MsText.small(v.fixedAddress, tone: MsTextTone.secondary),
                    CopyValue(value: sp.dnsName!, copyLabel: v.copyFixed, strong: true),
                  ],
                ),
              if (ip != null)
                MsStack(
                  gap: 4,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MsText.small(v.directIp, tone: MsTextTone.secondary),
                    CopyValue(value: '$ip:$port', copyLabel: s.actions.copyDirectIp),
                  ],
                ),
            ],
          ),
        // compact pill and button (24): the row is as tall as the text
        if (!push && check != null)
          MsCompact(
            child: MsRow(
              gap: 12,
              children: [
                MsPill(
                  s.port.state(check.state),
                  tone: switch (check.state) {
                    PortState.reachable => MsStatusTone.ok,
                    PortState.blocked => MsStatusTone.err,
                    PortState.pending => MsStatusTone.info,
                    PortState.off => MsStatusTone.neutral,
                  },
                ),
                MsText.small(
                  check.state == PortState.blocked
                      ? s.port.blockedHint(check.port ?? port, here: false)
                      : s.port.detail(
                          check.state,
                          check.port ?? port,
                          ago: check.checkedAt == null
                              ? null
                              : f.ago(app.localTime(check.checkedAt!), app.now()),
                        ),
                  tone: MsTextTone.secondary,
                ),
                if (check.state != PortState.off)
                  MsButton(
                    label: s.actions.retry,
                    semanticLabel: s.port.retryTip,
                    size: MsButtonSize.sm,
                    variant: MsButtonVariant.ghost,
                    icon: const MsIcon(MsIcons.refresh),
                    loading: _testing,
                    // during the test the hub already retries by itself
                    onPressed: _testing || check.state == PortState.pending ? null : _retest,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Simple confirmation (a single question).
Future<bool> _confirmOnce(
  BuildContext context, {
  required String title,
  required Widget body,
  required String confirm,
}) async {
  final s = context.s.actions;
  final r = await showMsDialog<bool>(
    context: context,
    builder: (c) => MsDialog(
      title: title,
      icon: const MsIcon(MsIcons.unlock),
      tone: MsDialogTone.warn,
      onDismiss: () => Navigator.of(c).pop(false),
      body: body,
      actions: [
        MsButton(label: s.cancel, onPressed: () => Navigator.of(c).pop(false)),
        MsButton(
          label: confirm,
          variant: MsButtonVariant.primary,
          onPressed: () => Navigator.of(c).pop(true),
        ),
      ],
    ),
  );
  return r ?? false;
}
