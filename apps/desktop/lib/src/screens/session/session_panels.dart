// Side panels of the session: saves, how to join, players, server and notes.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show JoinAddresses, JoinMain, defaultGamePort;

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../errors.dart';

/// Saves, automatic shutdown, upload in progress and server lag.
class SavesPanel extends StatelessWidget {
  const SavesPanel({super.key, required this.session});
  final SessionController session;

  @override
  Widget build(BuildContext context) => session.active
      ? Ticking(every: const Duration(seconds: 1), builder: _panel)
      : _panel(context);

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
        MsText(term, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
        MsText(value, strong: true),
      ],
    );

    final uploading = up != null && s.active;
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(t.panelSession),
        MsStack(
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
              MsProgress(
                value: up.fraction,
                semanticLabel: t.uploadProgress,
                label: t.uploadMeta(
                  context.s.fmt.size(up.done),
                  context.s.fmt.size(up.total),
                  context.s.fmt.size(up.bytesPerSecond),
                ),
                detail: up.secondsLeft == null
                    ? null
                    : t.timeLeft(context.s.fmt.timeLeft(Duration(seconds: up.secondsLeft!))),
              ),
            if (s.lagMs != null)
              MsAlert(
                tone: MsTone.stale,
                icon: MsIcons.warn,
                title: t.lagTitle,
                text: t.lagText(s.lagMs! / 1000),
              ),
          ],
        ),
      ],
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
    final port = s.launchInfo?.port ?? defaultGamePort;
    void copy(String text) => unawaited(copyText(context, text, done: context.s.actions.copied));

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
    final main = ja.main;
    final check = s.active ? mine?.portCheck : null;
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(t.panelAddress),
        main == null
            ? MsText(t.noAddress, role: MsTextRole.bodyS, tone: MsTextTone.secondary)
            : MsStack(
                gap: 12,
                children: [
                  // the address does not break in half: if there is no room the
                  // button goes below
                  MsWrap(
                    children: [
                      MsText(main, role: MsTextRole.address),
                      MsButton.icon(
                        icon: MsIcons.copy,
                        label: t.copyAddress(main),
                        onPressed: () => copy(main),
                      ),
                    ],
                  ),
                  if (ja.fixed != null && ja.direct != null)
                    MsWrap(
                      children: [
                        MsText(t.directIp, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
                        MsText(ja.direct!, role: MsTextRole.mono),
                        MsButton.icon(
                          icon: MsIcons.copy,
                          label: context.s.actions.copyDirectIp,
                          size: MsButtonSize.small,
                          onPressed: () => copy(ja.direct!),
                        ),
                      ],
                    ),
                  if (check != null) PortCheckRow(space: s.space, check: check),
                ],
              ),
      ],
    );
  }
}

/// Who is online, and since when.
class PlayersPanel extends StatelessWidget {
  const PlayersPanel({super.key, required this.session});
  final SessionController session;

  @override
  Widget build(BuildContext context) => session.active
      ? Ticking(every: const Duration(seconds: 1), builder: _panel)
      : _panel(context);

  Widget _panel(BuildContext context) {
    final s = session;
    final t = context.s.session;
    final now = s.now();
    final info = s.launchInfo;
    final players = s.players.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(
          t.panelOnline,
          trailing: MsText(
            t.playersCount(players.length, info?.maxPlayers),
            role: MsTextRole.bodyS,
          ),
        ),
        players.isEmpty
            ? MsText(t.nobodyYet, role: MsTextRole.bodyS, tone: MsTextTone.secondary)
            : MsList(
                children: [
                  for (final p in players)
                    MsListRow(
                      title: p.key,
                      meta: [
                        if (p.key == s.me) context.s.lock.you,
                        t.since(context.s.fmt.duration(now.difference(p.value))),
                      ],
                      leading: MsAvatar(p.key, decorative: true),
                    ),
                ],
              ),
      ],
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
    final port = info?.port ?? defaultGamePort;
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(t.panelServer),
        MsFacts([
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
          MsFact(t.folderTerm, s.folder, mono: true),
        ]),
      ],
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
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(t.panelNotices),
        MsStack(
          gap: 8,
          children: [
            for (final n in list)
              Row(
                spacing: PixelScope.of(context).d(8),
                children: [
                  MsIcon(
                    _info(n.code) ? MsIcons.info : MsIcons.warn,
                    color: _info(n.code) ? c.play : c.stale,
                  ),
                  Expanded(
                    child: MsText.rich([
                      MsSpan(context.s.fmt.clock(n.at), strong: true),
                      MsSpan('  ${t.noticeText(n.code, n.paths, context.s.sync)}'),
                    ], role: MsTextRole.bodyS),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  static bool _info(String code) => code == 'keptMine' || code == 'autostop';
}

/// Notice for a refused port «Try again»: the hub's expected refusals
/// (too soon, no lock, test off) are gentle notices, the rest is an
/// error.
MsToastData portRetryNotice(AppStrings s, Object e) {
  final expected = e is ApiError ? s.port.refused(e.code) : null;
  if (expected != null) return MsToastData(expected);
  return MsToastData(errorText(s, e), error: true);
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
      toasts.show(MsToastData(s.port.retrying));
    } on Object catch (e) {
      toasts.show(portRetryNotice(s, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final t = context.s.port;
    final c = widget.check;
    final port = c.port ?? defaultGamePort;
    final at = c.checkedAt;
    final meta = t.detail(
      c.state,
      port,
      ago: at == null ? null : context.s.fmt.ago(app.localTime(at), app.now()),
    );
    final (icon, tone) = switch (c.state) {
      PortState.reachable => (MsIcons.check, MsTone.free),
      PortState.blocked => (MsIcons.warn, MsTone.error),
      // test in progress: information, as on the web hub
      PortState.pending => (MsIcons.wait, MsTone.play),
      PortState.off => (MsIcons.info, MsTone.neutral),
    };
    return MsStack(
      gap: 8,
      children: [
        MsWrap(
          gap: 12,
          children: [
            MsStateMark(icon: icon, label: t.state(c.state), tone: tone),
            MsText(meta, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
            if (c.state != PortState.off)
              MsTooltip(
                message: t.retryTip,
                child: MsButton(
                  label: context.s.actions.retry,
                  size: MsButtonSize.small,
                  variant: MsButtonVariant.text,
                  icon: MsIcons.refresh,
                  loading: _busy,
                  // during the test the hub already retries by itself
                  onPressed: _busy || c.state == PortState.pending ? null : _retry,
                ),
              ),
          ],
        ),
        if (c.state == PortState.blocked)
          MsText(
            t.blockedHint(port, here: true),
            role: MsTextRole.bodyS,
            tone: MsTextTone.secondary,
          ),
      ],
    );
  }
}
