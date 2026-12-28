// Side panels of the session: saves, how to join, players, server and notes.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../app.dart';
import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import '../errors.dart';
import 'ticking.dart';

/// Saves, automatic shutdown, upload in progress and server lag.
class SavesPanel extends StatelessWidget {
  const SavesPanel({super.key, required this.session});
  final SessionController session;

  @override
  Widget build(BuildContext context) => session.active ? Ticking(builder: _panel) : _panel(context);

  Widget _panel(BuildContext context) {
    final s = session;
    final t = context.s.session;
    final now = s.now();
    final saved = s.lastSaved;
    final up = s.upload;
    final next = s.nextSaveAt;
    final after = s.config.emptyStopAfter?.inMinutes ?? 30;
    final g = PixelScope.of(context);

    Widget cell(String term, String value) => MsStack(
      gap: 2,
      children: [
        MsText.small(term, tone: MsTextTone.secondary),
        MsText(value, weight: 600, tabular: true),
      ],
    );

    final uploading = up != null && s.active;
    return MsPanel(
      title: t.panelSession,
      child: MsStack(
        gap: 16,
        children: [
          Table(
            children: [
              TableRow(
                children: [
                  Padding(
                    padding: EdgeInsets.only(right: g.d(16)),
                    child: cell(
                      t.onHub,
                      uploading
                          ? t.uploadingValue((up.fraction * 100).round())
                          : saved == null
                          ? t.nothingYet
                          : context.s.fmt.clockAgo(saved.at, now),
                    ),
                  ),
                  cell(
                    t.nextSave,
                    next == null ? '—' : t.inTime(context.s.fmt.countdown(next.difference(now))),
                  ),
                ],
              ),
            ],
          ),
          // full width: in a table column "30 min without players" wrapped
          // with empty space beside it
          cell(t.autostopTerm, s.autostop ? t.autostopValue(after) : t.autostopOff),
          if (uploading)
            MsStack(
              gap: 4,
              children: [
                MsProgress(value: up.fraction, semanticLabel: t.uploadProgress),
                MsProgressMeta(
                  start: MsText.small(
                    t.uploadMeta(
                      context.s.fmt.size(up.done),
                      context.s.fmt.size(up.total),
                      context.s.fmt.size(up.bytesPerSecond),
                    ),
                    tabular: true,
                  ),
                  end: up.secondsLeft == null
                      ? null
                      : MsText.small(
                          t.timeLeft(context.s.fmt.timeLeft(Duration(seconds: up.secondsLeft!))),
                        ),
                ),
              ],
            ),
          if (s.lagMs != null)
            MsAlert(
              tone: MsAlertTone.warn,
              icon: const MsIcon(MsIcons.warn),
              title: t.lagTitle,
              text: t.lagText(s.lagMs! / 1000),
            ),
        ],
      ),
    );
  }
}

/// How the others join, with the check of the port.
class AddressPanel extends StatelessWidget {
  const AddressPanel({super.key, required this.session});
  final SessionController session;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final app = AppStateScope.of(context);
    final t = context.s.session;
    final port = s.launchInfo?.port ?? defaultMcPort;
    void copy(String text) => unawaited(copyText(context, text, context.s.actions.copied));

    // the hub's fixed address (DNS) if there is one, then the direct IP seen
    // by the hub; without a hub, this PC's interfaces
    final sp = app.space(s.space);
    final mine = sp?.lock != null && sp!.lock!.memberId == app.me?.id ? sp.lock : null;
    // another's lock (session ended, server forced) says nothing about this
    // PC
    final ip = [
      mine?.ip,
      ...s.addresses,
    ].firstWhere((a) => a != null && a.isNotEmpty, orElse: () => null);
    final JoinAddresses ja = (
      fixed: s.active && sp?.dnsName != null && sp!.dnsName!.isNotEmpty ? sp.dnsName : null,
      direct: ip == null ? null : '$ip:$port',
    );
    final main = ja.fixed ?? ja.direct;
    final check = s.active ? mine?.portCheck : null;
    return MsPanel(
      title: t.panelAddress,
      child: main == null
          ? MsText.small(t.noAddress, tone: MsTextTone.secondary)
          : MsStack(
              gap: 12,
              children: [
                // the address in the box, «Copy» beside it and equal height;
                // the address does not break in half: if there is no room the
                // button goes below
                MsRow(
                  gap: 8,
                  children: [
                    // 44 px like the square button beside it
                    MsSlot(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                      child: MsText.mono(main, weight: 700),
                    ),
                    MsButton.icon(
                      icon: const MsIcon(MsIcons.copy),
                      semanticLabel: t.copyAddress(main),
                      onPressed: () => copy(main),
                    ),
                  ],
                ),
                if (ja.fixed != null && ja.direct != null)
                  MsRow(
                    gap: 8,
                    children: [
                      MsText.small(t.directIp, tone: MsTextTone.secondary),
                      MsCode(ja.direct!),
                      MsButton.icon(
                        icon: const MsIcon(MsIcons.copy),
                        semanticLabel: context.s.actions.copyDirectIp,
                        size: MsButtonSize.sm,
                        onPressed: () => copy(ja.direct!),
                      ),
                    ],
                  ),
                if (check != null) PortCheckRow(space: s.space, check: check),
              ],
            ),
    );
  }
}

/// Who is online, and since when.
class PlayersPanel extends StatelessWidget {
  const PlayersPanel({super.key, required this.session});
  final SessionController session;

  @override
  Widget build(BuildContext context) => session.active ? Ticking(builder: _panel) : _panel(context);

  Widget _panel(BuildContext context) {
    final s = session;
    final t = context.s.session;
    final now = s.now();
    final info = s.launchInfo;
    final players = s.players.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    return MsPanel(
      title: t.panelOnline,
      actions: [MsText.small(t.playersCount(players.length, info?.maxPlayers), tabular: true)],
      padding: MsPanelPadding.tight,
      child: players.isEmpty
          ? MsText.small(t.nobodyYet, tone: MsTextTone.secondary)
          : MsList(
              flat: true,
              children: [
                for (final p in players)
                  MsListRow(
                    title: p.key,
                    meta: listMeta([
                      if (p.key == s.me) context.s.lock.you,
                      t.since(context.s.fmt.duration(now.difference(p.value))),
                    ]),
                    lead: MsAvatar(
                      p.key,
                      size: MsAvatarSize.small,
                      semanticLabel: t.avatarOf(p.key),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// How the server was started.
class ServerPanel extends StatelessWidget {
  const ServerPanel({super.key, required this.session});
  final SessionController session;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final t = context.s.session;
    final info = s.launchInfo;
    final port = info?.port ?? defaultMcPort;
    return MsPanel(
      title: t.panelServer,
      child: MsFacts([
        MsFact(t.launchTerm, info?.label ?? '—'),
        MsFact(t.javaTerm, info == null ? '—' : (info.javaVersion ?? t.javaFromScript)),
        MsFact(
          t.memoryTerm,
          info == null
              ? '—'
              : info.xmxMiB == null
              ? t.memoryFromScript
              : context.s.fmt.memory(info.xmxMiB!),
        ),
        MsFact(t.portTerm, '$port'),
        MsFact(t.folderTerm, s.folder, child: MsText.mono(s.folder)),
      ]),
    );
  }
}

/// Recent notes of the session, if any.
class NoticesPanel extends StatelessWidget {
  const NoticesPanel({super.key, required this.session});
  final SessionController session;

  @override
  Widget build(BuildContext context) {
    final t = context.s.session;
    final c = MsTheme.colorsOf(context);
    final list = session.notices.take(6).toList();
    // without notes the panel is not needed (WARN rows are in the console)
    if (list.isEmpty) return const SizedBox.shrink();
    return MsPanel(
      title: t.panelNotices,
      child: MsStack(
        gap: 8,
        children: [
          for (final n in list)
            MsRow(
              wrap: false,
              gap: 8,
              children: [
                MsIcon(
                  _info(n.code) ? MsIcons.info : MsIcons.warn,
                  color: _info(n.code) ? c.info : c.warn,
                ),
                Expanded(
                  child: MsText.rich([
                    MsSpan(context.s.fmt.clock(n.at), strong: true),
                    MsSpan('  ${t.noticeText(n.code, n.paths, context.s.sync)}'),
                  ], kind: MsTextKind.small),
                ),
              ],
            ),
        ],
      ),
    );
  }

  static bool _info(String code) => code == 'keptMine' || code == 'autostop';
}

/// Notice for a refused port «Try again»: the hub's expected refusals
/// (too soon, no lock, test off) are gentle notices, the rest is an
/// error.
(String, MsToastTone) portRetryNotice(AppStrings s, Object e) {
  final expected = e is ApiError ? s.port.refused(e.code) : null;
  if (expected != null) return (expected, MsToastTone.warn);
  return (errorText(s, e), MsToastTone.err);
}

/// Outcome of the port test the hub ran towards this PC, with
/// «Try again». Updates by itself with the `port` event.
class PortCheckRow extends StatefulWidget {
  const PortCheckRow({super.key, required this.space, required this.check});
  final String space;
  final PortCheck check;

  @override
  State<PortCheckRow> createState() => _PortCheckRowState();
}

class _PortCheckRowState extends State<PortCheckRow> {
  var _busy = false;

  Future<void> _retry() async {
    final app = AppStateScope.read(context);
    final s = context.s;
    final toasts = ToastScope.of(context);
    setState(() => _busy = true);
    try {
      await app.retryPortCheck(widget.space);
      toasts.show(MsToastData(title: s.port.retrying, tone: MsToastTone.ok));
    } on Object catch (e) {
      final (msg, tone) = portRetryNotice(s, e);
      toasts.show(MsToastData(title: msg, tone: tone));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final t = context.s.port;
    final c = widget.check;
    final port = c.port ?? defaultMcPort;
    final at = c.checkedAt;
    final meta = t.detail(
      c.state,
      port,
      ago: at == null ? null : context.s.fmt.ago(app.localTime(at), app.now()),
    );
    final tone = switch (c.state) {
      PortState.reachable => MsStatusTone.ok,
      PortState.blocked => MsStatusTone.err,
      // test in progress: information, as on the web hub
      PortState.pending => MsStatusTone.info,
      PortState.off => MsStatusTone.neutral,
    };
    return MsStack(
      gap: 8,
      children: [
        // compact pill and button (24): the row is as tall as the text
        MsCompact(
          child: MsRow(
            children: [
              MsPill(t.state(c.state), tone: tone),
              MsText.small(meta, tone: MsTextTone.secondary),
              if (c.state != PortState.off)
                MsTooltip(
                  message: t.retryTip,
                  child: MsButton(
                    label: context.s.actions.retry,
                    size: MsButtonSize.sm,
                    variant: MsButtonVariant.ghost,
                    icon: const MsIcon(MsIcons.refresh),
                    loading: _busy,
                    // during the test the hub already retries by itself
                    onPressed: _busy || c.state == PortState.pending ? null : _retry,
                  ),
                ),
            ],
          ),
        ),
        if (c.state == PortState.blocked)
          MsText.small(t.blockedHint(port, here: true), tone: MsTextTone.secondary),
      ],
    );
  }
}
