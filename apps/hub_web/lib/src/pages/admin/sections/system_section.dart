// System (read-only): version, uptime, disk, HTTP address, DNS, allowed hosts,
// data folder, initial admins, download and signature of updates, time zone,
// web UI build. Below the label of values that come from environment variables
// sits the variable name with the padlock.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../widgets/feedback.dart';
import '../admin_data.dart';
import '../widgets/disk_level.dart';
import '../widgets/section_load.dart';

/// Signature state of the published updates.
enum SigningState { none, all, some, unsigned }

SigningState signingOf(List<UpdateChannel> u) {
  if (u.isEmpty) return SigningState.none;
  final n = u.where((c) => c.signed).length;
  return n == u.length
      ? SigningState.all
      : n == 0
      ? SigningState.unsigned
      : SigningState.some;
}

class SystemSection extends StatelessWidget {
  const SystemSection({super.key});

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final s = context.s;
    final a = s.admin.access;
    final sys = d.system;
    if (sys == null) {
      return SectionLoad(error: d.systemError, title: a.systemError, onRetry: d.reloadSystem);
    }
    Widget text(String t) => MsText(t);
    Widget none(String t) => MsText(t, tone: MsTextTone.secondary);
    Widget mono(String t) => MsText(t, role: MsTextRole.mono);
    // a long value wraps only if there is no room
    Widget row(String label, Widget value, {String? hint, String? env, Widget? below}) =>
        MsSettingRow(
          title: label,
          description: hint,
          source: env,
          sourceLabel: env == null ? null : s.admin.envSet,
          wideControl: true,
          control: value,
          below: below,
        );
    final dns = sys.dns;
    return MsStack(
      children: [
        MsSplitRow(
          start: Align(
            alignment: Alignment.centerLeft,
            child: MsChip(a.readOnly, icon: MsIcons.lock),
          ),
          end: MsButton(
            label: a.copyDiag,
            icon: MsIcons.copy,
            onPressed: () => copyToClipboard(context, diagnostics(sys)),
          ),
        ),
        MsList(
          children: [
            row(
              a.version,
              text(sys.build == null ? sys.version : a.versionBuild(sys.version, sys.build!)),
            ),
            row(a.uptime, text(a.uptimeValue(Duration(milliseconds: sys.time - sys.startedAt)))),
            row(
              a.disk,
              text(a.diskValue(s.fmt.size(sys.disk.free), s.fmt.size(sys.disk.total))),
              below: MsProgress(
                value: diskUsed(sys.disk),
                flat: true,
                semanticLabel: a.disk,
                valueLabel: s.fmt.percentSpaced(diskUsed(sys.disk)),
                tone: diskTone(sys.disk),
              ),
            ),
            row(a.http, mono(sys.http), env: 'MINESYNC_ADDR'),
            row(
              a.dns,
              dns.zone == null
                  ? none(a.dnsNone)
                  : MsStateMark(
                      icon: dns.on ? MsIcons.check : MsIcons.warn,
                      label: dns.on ? a.dnsOn : a.dnsOff,
                      tone: dns.on ? MsTone.free : MsTone.stale,
                    ),
              hint: a.dnsHint,
              env: 'MINESYNC_DNS_ZONE, _ADDR',
              below: dns.zone == null
                  ? null
                  : MsStack(
                      gap: 4,
                      children: [
                        mono(a.dnsValue(dns.zone!, dns.addr ?? ':53')),
                        if (dns.error != null)
                          MsText(a.dnsBindError(dns.error!), tone: MsTextTone.error),
                      ],
                    ),
            ),
            row(
              a.hosts,
              sys.allowedHosts.isEmpty
                  ? none(a.hostsNone)
                  : MsWrap(gap: 12, children: [for (final h in sys.allowedHosts) mono(h)]),
              hint: a.hostsHint,
              env: 'MINESYNC_HOSTS',
            ),
            row(a.dataDir, mono(sys.dataDir), env: 'MINESYNC_DATA'),
            row(
              a.admins,
              text(sys.admins.isEmpty ? a.adminsNone : sys.admins.join(', ')),
              env: 'MINESYNC_ADMINS',
            ),
            if (sys.minFreeEnv != null)
              row(a.minFreeEnv, text(s.fmt.size(sys.minFreeEnv!)), env: 'MINESYNC_MIN_FREE'),
            row(
              a.dl,
              sys.updates.isEmpty
                  ? none(a.dlNone)
                  : text([for (final u in sys.updates) '${u.platform} ${u.version}'].join(', ')),
              env: 'MINESYNC_DL',
            ),
            row(a.signing, switch (signingOf(sys.updates)) {
              SigningState.none => none(a.noUpdates),
              SigningState.all => MsStateMark(
                icon: MsIcons.key,
                label: a.signed,
                tone: MsTone.free,
              ),
              final st => MsStateMark(
                icon: MsIcons.warn,
                label: st == SigningState.some ? a.partlySigned : a.unsigned,
                tone: MsTone.stale,
              ),
            }, hint: a.signingHint),
            row(a.tz, mono(sys.timeZone ?? '—'), env: 'TZ'),
            row(
              a.web,
              sys.webBuild == null ? none('—') : mono(a.webValue(sys.webBuild!)),
              env: 'MINESYNC_WEB',
            ),
          ],
        ),
      ],
    );
  }
}

/// Text to paste into a report: no member names or addresses, only the hub
/// configuration.
String diagnostics(SystemInfo s) => [
  'MineSync hub ${s.version}${s.build == null ? '' : ' (${s.build})'}',
  'uptime_s: ${(s.time - s.startedAt) ~/ 1000}',
  'disk: free=${s.disk.free} total=${s.disk.total} minFree=${s.disk.minFree}',
  'http: ${s.http}',
  'dns: on=${s.dns.on} zone=${s.dns.zone ?? '-'} addr=${s.dns.addr ?? '-'}'
      '${s.dns.error == null ? '' : ' error=${s.dns.error}'}',
  'hosts: ${s.allowedHosts.length}',
  'data: ${s.dataDir}',
  'minFreeEnv: ${s.minFreeEnv ?? '-'}',
  'dl: ${s.dlDir == null ? '-' : 'set'}',
  for (final u in s.updates) 'update ${u.platform} ${u.version} signed=${u.signed}',
  'tz: ${s.timeZone ?? '-'}',
  'web: ${s.webBuild ?? '-'}',
].join('\n');
