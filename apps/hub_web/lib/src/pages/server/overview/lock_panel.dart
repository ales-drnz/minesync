// Session and address: live lock, players, fixed address and direct IP to copy,
// port test, forced release.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show LockBadge, LockView;

import '../../../l10n/l10n.dart';
import '../../../widgets/feedback.dart';
import '../../../state/hub_state.dart';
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
        expected == null ? toastError(context, e) : toast(context, expected);
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _release({required bool stale}) async {
    final s = context.s;
    final v = s.server;
    final l = sp.lock!;
    final cancel = s.actions.cancel;
    final head = s.fmt.gen(sp.headN);
    final ok = await showMsConfirm(
      context: context,
      steps: [
        if (stale)
          MsConfirmStep(
            title: v.releaseStaleTitle(l.name),
            body: MsText(v.releaseStaleBody(l.name, head)),
            cancelLabel: cancel,
            confirmLabel: v.releaseStale,
            icon: MsIcons.unlock,
            tone: MsDialogTone.warn,
          )
        else ...[
          MsConfirmStep(
            title: v.forceTitle(sp.name),
            body: MsText(v.forceBody1(l.name, l.info.players.length)),
            cancelLabel: cancel,
            confirmLabel: v.forceContinue,
            step: v.step(1, 2),
            icon: MsIcons.warn,
          ),
          MsConfirmStep(
            title: v.forceTitle2,
            body: MsText(v.forceBody2(l.name, head)),
            cancelLabel: cancel,
            confirmLabel: v.forceRelease,
            step: v.step(2, 2),
            icon: MsIcons.unlock,
          ),
        ],
      ],
    );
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
    final view = LockView.of(sp, me: app.me);
    final l = sp.lock;
    final now = app.now();
    MsText small(String text) => MsText(text, role: MsTextRole.bodyS, tone: MsTextTone.secondary);
    return MsStack(
      children: [
        MsSectionHead(v.lockTitle),
        ...switch (view) {
          LockView.playing || LockView.mine || LockView.uploading => _playing(context, l!, now),
          LockView.stale => [
            MsWrap(
              gap: 12,
              children: [
                LockBadge(view),
                small(
                  v.staleSince(
                    l!.lastBeat <= 0 ? null : f.duration(now.difference(app.localTime(l.lastBeat))),
                  ),
                ),
              ],
            ),
            MsAlert(
              tone: MsTone.stale,
              title: v.staleTitle(l.name),
              text: v.staleText(
                f.gen(sp.headN),
                sp.head == null ? null : f.clockOn(app.localTime(sp.head!.ts), now),
                l.name,
              ),
            ),
          ],
          LockView.free => [
            MsWrap(gap: 12, children: [LockBadge(view), small(_lastSession(context, now))]),
            MsText.rich([
              MsSpan(v.freeHowTo1),
              MsSpan(s.actions.play, strong: true),
              MsSpan(v.freeHowTo2(sp.dnsName)),
            ]),
          ],
        },
        if (view != LockView.free)
          MsSplitRow(
            start: small(switch (view) {
              LockView.stale => v.releaseStaleNote,
              _ => app.isAdmin ? v.forceAdminNote(l!.name) : v.forceMemberNote(l!.name),
            }),
            end: view == LockView.stale
                ? MsButton(
                    label: v.releaseStale,
                    variant: MsButtonVariant.primary,
                    icon: MsIcons.unlock,
                    loading: _releasing,
                    onPressed: _releasing ? null : () => _release(stale: true),
                  )
                : MsButton(
                    label: v.forceRelease,
                    variant: MsButtonVariant.danger,
                    icon: MsIcons.unlock,
                    loading: _releasing,
                    onPressed: _releasing || !app.isAdmin ? null : () => _release(stale: false),
                  ),
          ),
      ],
    );
  }

  String _lastSession(BuildContext context, DateTime now) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final last = sp.lastSession;
    if (last == null) return s.server.nobodyHosts;
    final start = app.localTime(last.start);
    final end = last.end == null ? null : s.fmt.clock(app.localTime(last.end!));
    return s.server.lastSession(last.name, s.fmt.when(start, now), end);
  }

  List<Widget> _playing(BuildContext context, LockHolder l, DateTime now) {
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
    return [
      MsWrap(
        gap: 12,
        children: [
          LockBadge(LockView.of(sp, me: app.me)),
          MsText(l.name, role: MsTextRole.label),
          MsText.rich(
            [
              MsSpan(push ? v.pushSince : v.sessionSince),
              MsSpan(f.duration(now.difference(app.localTime(l.since))), strong: true),
              if (head != null) MsSpan(s.overview.lastSave(f.ago(app.localTime(head.ts), now))),
            ],
            role: MsTextRole.bodyS,
            tone: MsTextTone.secondary,
          ),
        ],
      ),
      if (players.isNotEmpty)
        MsWrap(
          children: [
            ExcludeSemantics(child: MsAvatars(players)),
            MsText.rich([
              MsSpan(v.onlineList(players.length), strong: true),
              MsSpan(' ${players.map((p) => p == l.name ? v.host(p) : p).join(', ')}'),
            ]),
          ],
        ),
      if (!push && (sp.dnsName != null || ip != null))
        MsStack(
          gap: 8,
          children: [
            MsText(v.joinOn, role: MsTextRole.label),
            MsList(
              children: [
                if (sp.dnsName != null)
                  _Address(value: sp.dnsName!, note: v.fixedAddress, copyLabel: v.copyFixed),
                if (ip != null)
                  _Address(value: '$ip:$port', note: v.directIp, copyLabel: s.actions.copyDirectIp),
              ],
            ),
          ],
        ),
      if (!push && check != null)
        MsSplitRow(
          start: MsWrap(
            gap: 12,
            children: [
              _portMark(s, check.state),
              MsText(
                check.state == PortState.blocked
                    ? s.port.blockedHint(check.port ?? port, here: false)
                    : s.port.detail(
                        check.state,
                        check.port ?? port,
                        ago: check.checkedAt == null
                            ? null
                            : f.ago(app.localTime(check.checkedAt!), app.now()),
                      ),
                role: MsTextRole.bodyS,
                tone: MsTextTone.secondary,
              ),
            ],
          ),
          end: check.state == PortState.off
              ? const SizedBox.shrink()
              : MsButton(
                  label: s.actions.retry,
                  semanticLabel: s.port.retryTip,
                  icon: MsIcons.refresh,
                  loading: _testing,
                  // during the test the hub already retries by itself
                  onPressed: _testing || check.state == PortState.pending ? null : _retest,
                ),
        ),
    ];
  }

  static Widget _portMark(WebStrings s, PortState state) {
    final (icon, tone) = switch (state) {
      PortState.reachable => (MsIcons.check, MsTone.free),
      PortState.blocked => (MsIcons.warn, MsTone.error),
      PortState.pending => (MsIcons.wait, MsTone.play),
      PortState.off => (MsIcons.min, MsTone.neutral),
    };
    return MsStateMark(icon: icon, label: s.port.state(state), tone: tone);
  }
}

/// An address to join on, with its «Copy».
class _Address extends StatelessWidget {
  const _Address({required this.value, required this.note, required this.copyLabel});

  final String value;
  final String note;
  final String copyLabel;

  @override
  Widget build(BuildContext context) => MsRowBox(
    controls: true,
    child: MsStack(
      gap: 4,
      children: [
        CopyValue(value: value, copyLabel: copyLabel, role: MsTextRole.address),
        MsText(note, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
      ],
    ),
  );
}
