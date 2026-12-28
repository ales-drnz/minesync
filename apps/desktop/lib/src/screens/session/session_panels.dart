// Beside the console: how to join, who is online, facts and notes of the
// session.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../errors.dart';
import 'session_status.dart';

/// How the others join, with the check of the port.
class AddressPanel extends StatefulWidget {
  const AddressPanel({super.key, required this.session});
  final SessionController session;

  @override
  State<AddressPanel> createState() => _AddressPanelState();
}

class _AddressPanelState extends State<AddressPanel> {
  var _testing = false;

  Future<void> _retry() async {
    final app = AppStateScope.read(context);
    final s = context.s;
    final toasts = ToastScope.of(context);
    setState(() => _testing = true);
    try {
      await app.retryPortCheck(widget.session.space);
      toasts.show(MsToastData(s.port.retrying));
    } on Object catch (e) {
      toasts.show(portRetryNotice(s, e));
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final app = AppStateScope.of(context);
    final j = context.s.join;
    final a = context.s.actions;
    void copy(String text) => unawaited(copyText(context, text, done: a.copied));

    // the hub's fixed address (DNS) if there is one, then the direct IP seen
    // by the hub; without a hub, this PC's interfaces. Another's lock (server
    // forced a moment ago) says nothing about this PC
    final sp = app.space(s.space);
    final mine = sp?.lock != null && sp!.lock!.memberId == app.me?.id ? sp.lock : null;
    final ip = [
      mine?.ip,
      ...s.addresses,
    ].firstWhere((a) => a != null && a.isNotEmpty, orElse: () => null);
    final name = sp?.dnsName ?? '';
    final direct = ip == null ? null : '$ip:${s.launchInfo?.port ?? defaultGamePort}';
    final check = mine?.portCheck;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MsSectionHead(j.title),
        if (name.isEmpty && direct == null)
          MsText(context.s.session.noAddress, tone: MsTextTone.secondary)
        else
          MsList(
            children: [
              if (name.isNotEmpty)
                CopyBox(
                  label: j.address,
                  value: name,
                  note: j.addressNote,
                  copyLabel: a.copyAddress,
                  strong: true,
                  onCopy: () => copy(name),
                ),
              if (direct != null)
                CopyBox(
                  label: j.directIp,
                  value: direct,
                  note: name.isEmpty ? null : j.directIpNote,
                  copyLabel: a.copyDirectIp,
                  strong: name.isEmpty,
                  onCopy: () => copy(direct),
                ),
              if (check != null)
                PortCheckRow(check: check, here: true, testing: _testing, onRetry: _retry),
            ],
          ),
      ],
    );
  }
}

/// Notice for a refused port test: the hub's expected refusals (too soon, no
/// lock, test off) are plain, the rest is an error.
MsToastData portRetryNotice(AppStrings s, Object e) {
  final expected = e is ApiError ? s.port.refused(e.code) : null;
  if (expected != null) return MsToastData(expected);
  return MsToastData(errorText(s, e), error: true);
}

/// Who is online, and since when.
class PlayersPanel extends StatelessWidget {
  const PlayersPanel({super.key, required this.session});
  final SessionController session;

  @override
  Widget build(BuildContext context) => Ticking(
    every: const Duration(seconds: 10),
    builder: (context) {
      final s = session;
      final players = s.players.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MsSectionHead(
            context.s.join.online,
            trailing: OnlineCount(players.length, max: s.launchInfo?.maxPlayers),
          ),
          if (players.isEmpty)
            MsText(context.s.session.nobodyYet, tone: MsTextTone.secondary)
          else
            MsList(
              children: [
                for (final p in players)
                  OnlineRow(p.key, isHost: p.key == s.me, isMe: p.key == s.me, since: p.value),
              ],
            ),
        ],
      );
    },
  );
}

/// Saves, the stop without players and how the server was started.
class FactsPanel extends StatelessWidget {
  const FactsPanel({super.key, required this.session});
  final SessionController session;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final t = context.s.session;
    final f = context.s.fmt;
    final saved = s.lastSaved;
    final info = s.launchInfo;
    // the final upload is at the top of the page
    final up = s.active && s.phase != SessionPhase.finalPush ? s.upload : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MsSectionHead(t.panelSession),
        if (up != null) ...[TransferBar(up, label: t.uploading), const PixelGap(0, 16)],
        MsFacts([
          if (saved == null)
            MsFact(t.lastSave, t.nothingYet)
          else
            _time(t.lastSave, () => f.clockAgo(saved.at, s.now())),
          if (s.nextSaveAt case final next?)
            _time(
              t.nextSave,
              // the next one is known only while the game runs
              () => t.inTime(f.countdown((s.nextSaveAt ?? next).difference(s.now()))),
            ),
          if (s.active)
            MsFact(
              t.autostopTerm,
              s.autostop
                  ? t.autostopValue(s.config.emptyStopAfter?.inMinutes ?? 30)
                  : t.autostopOff,
            ),
          if (info != null) ...[
            MsFact(t.launchTerm, info.label),
            MsFact(t.javaTerm, info.javaVersion ?? t.javaFromScript),
            MsFact(t.memoryTerm, info.xmxMiB == null ? t.memoryFromScript : f.memory(info.xmxMiB!)),
            MsFact(t.portTerm, '${info.port ?? defaultGamePort}'),
          ],
          MsFact(t.folderTerm, s.folder, mono: true),
        ]),
      ],
    );
  }

  /// A fact that changes with the time, alone.
  static MsFact _time(String term, String Function() value) => MsFact.widget(
    term,
    Ticking(
      every: const Duration(seconds: 1),
      builder: (_) => MsText(value(), role: MsTextRole.label),
    ),
  );
}

/// Recent notes of the session, if any (the warnings of the server are in the
/// console).
class NoticesPanel extends StatelessWidget {
  const NoticesPanel({super.key, required this.session});
  final SessionController session;

  @override
  Widget build(BuildContext context) {
    final t = context.s.session;
    final c = MsTheme.colorsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MsSectionHead(t.panelNotices),
        MsStack(
          children: [
            for (final n in session.notices.take(6))
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: PixelScope.of(context).d(12),
                children: [
                  if (const {'keptMine', 'autostop', 'localBackup'}.contains(n.code))
                    MsIcon(MsIcons.info, color: c.play)
                  else
                    MsIcon(MsIcons.warn, color: c.stale),
                  Expanded(
                    child: MsStack(
                      gap: 0,
                      children: [
                        MsText(t.noticeText(n.code, n.paths, context.s.sync)),
                        MsText(
                          context.s.fmt.clock(n.at),
                          role: MsTextRole.bodyS,
                          tone: MsTextTone.secondary,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
