// The state of a server with what can be done from the hub: zip, address to
// copy, release of the lock. While it is open, how to join and who is on it.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/feedback.dart';
import '../server_data.dart';
import '../widgets/breakable.dart';

class SessionPanel extends StatefulWidget {
  const SessionPanel({super.key, required this.space});
  final SpaceSummary space;

  @override
  State<SessionPanel> createState() => _SessionPanelState();
}

class _SessionPanelState extends State<SessionPanel> {
  /// Outcome of a test asked from here, until the live summary overrides it.
  PortCheck? _port;
  int? _portSince;
  bool _testing = false;
  bool _releasing = false;

  SpaceSummary get sp => widget.space;

  @override
  void didUpdateWidget(SessionPanel old) {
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

  Future<void> _release({required bool force}) async {
    final app = HubStateScope.read(context);
    final l = sp.lock!;
    final ok = force
        ? await confirmForceRelease(context, sp)
        : await confirmRelease(context, sp, me: app.me);
    if (!ok || !mounted) return;
    setState(() => _releasing = true);
    try {
      await app.api.forceReleaseLock(sp.id, expect: l);
      if (!mounted) return;
      toast(context, context.s.takeover.released(sp.name));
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
    final view = LockView.of(sp, me: app.me);
    final addresses = joinAddresses(sp);
    final address = view.isOpen ? addresses.main : null;
    final head = sp.head;
    return MsStack(
      gap: 24,
      children: [
        ServerHero(
          space: sp,
          me: app.me,
          image: app.platform.networkImage(app.api.iconUrl(sp.id)),
          text: view == LockView.free
              ? s.server.freeText(sp.dnsName == null ? null : breakable(sp.dnsName!))
              : null,
          note: switch (view) {
            LockView.free => _lastSession(context),
            LockView.stale => s.takeover.releaseNote,
            _ => null,
          },
          address: address == null ? null : breakable(address),
          actions: [
            if (head != null)
              MsButton(
                label: s.server.zip,
                icon: MsIcons.download,
                onPressed: () => app.platform.download(
                  app.api.zipUrl(sp.id, n: head.n),
                  filename: '${sp.id}-${head.n}.zip',
                ),
              ),
            if (address != null)
              MsButton(
                label: s.actions.copyAddress,
                icon: MsIcons.copy,
                variant: MsButtonVariant.primary,
                onPressed: () => copyToClipboard(context, address),
              ),
            if (view == LockView.stale)
              MsButton(
                label: '${s.takeover.release}…',
                icon: MsIcons.unlock,
                variant: MsButtonVariant.primary,
                loading: _releasing,
                onPressed: _releasing ? null : () => _release(force: false),
              ),
          ],
        ),
        if (view == LockView.stale && head != null) WorldWhere(space: sp, canForce: false),
        if (view.isOpen)
          MsColumns(
            children: [if (address != null) (1, _join(context, addresses)), (1, _online(context))],
          )
        else if (view == LockView.uploading)
          _force(context),
      ],
    );
  }

  /// Null without one: the hero then says who saved last.
  String? _lastSession(BuildContext context) {
    final last = sp.lastSession;
    if (last == null) return null;
    final app = HubStateScope.of(context);
    final f = context.s.fmt;
    return '${context.s.server.lastSession(last.name, f.when(app.localTime(last.start), app.now()), last.end == null ? null : f.clock(app.localTime(last.end!)))}.';
  }

  Widget _join(BuildContext context, JoinAddresses a) {
    final s = context.s;
    final check = _port ?? sp.lock!.portCheck;
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(s.join.title),
        MsList(
          semanticLabel: s.join.title,
          children: [
            if (a.fixed case final fixed?)
              CopyBox(
                label: s.join.address,
                value: breakable(fixed),
                note: s.join.addressNote,
                strong: true,
                copyLabel: s.actions.copyAddress,
                onCopy: () => copyToClipboard(context, fixed),
              ),
            if (a.direct case final direct?)
              CopyBox(
                label: s.join.directIp,
                value: breakable(direct),
                note: a.fixed == null ? null : s.join.directIpNote,
                copyLabel: s.actions.copyDirectIp,
                onCopy: () => copyToClipboard(context, direct),
              ),
            if (check != null)
              PortCheckRow(
                check: check,
                port: sp.lock!.info.port,
                testing: _testing,
                onRetry: _retest,
              ),
          ],
        ),
      ],
    );
  }

  Widget _online(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final l = sp.lock!;
    final players = l.info.players;
    final max = ServerDataScope.of(context).world.value?.properties?.maxPlayers;
    return MsStack(
      children: [
        MsStack(
          gap: 0,
          children: [
            MsSectionHead(s.join.online, trailing: OnlineCount(players.length, max: max)),
            if (players.isEmpty)
              MsText(s.server.nobodyOnline, tone: MsTextTone.secondary)
            else
              MsList(
                semanticLabel: s.join.online,
                children: [
                  for (final p in players)
                    OnlineRow(p, isHost: p == l.name, isMe: p == app.me?.name),
                ],
              ),
          ],
        ),
        _force(context),
      ],
    );
  }

  /// A live lock: only an admin can end it.
  Widget _force(BuildContext context) {
    final admin = HubStateScope.of(context).isAdmin;
    final t = context.s.takeover;
    return MsSplitRow(
      start: MsText(
        t.forceReleaseNote(sp.lock!.name, admin: admin),
        role: MsTextRole.bodyS,
        tone: MsTextTone.secondary,
      ),
      end: MsButton(
        label: '${t.forceRelease}…',
        icon: MsIcons.unlock,
        loading: _releasing,
        onPressed: _releasing || !admin ? null : () => _release(force: true),
      ),
    );
  }
}
