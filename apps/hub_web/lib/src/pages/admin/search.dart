// Search of a setting among all the sections.

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../router.dart';
import 'admin_page.dart';

/// Every setting: its section, its name, and what else finds it (its sentence,
/// words that are not in the texts).
List<(AdminSection, String, String)> searchIndex(WebStrings s) {
  final a = s.admin;
  final x = a.access;
  final b = a.bot;
  return [
    for (final (t, k) in [(a.nameLabel, a.nameHint), (a.langLabel, a.langHint)])
      (AdminSection.general, t, k),
    for (final (t, k) in [
      (x.membersTitle, '${x.colRole} ${x.makeAdmin}'),
      (x.trust, x.trustHint),
      (x.refresh, x.refreshHint),
      (x.ztUrl, 'ztnet_url'),
      (x.ztToken, 'ztnet_api_token'),
      (x.ztNetwork, 'ztnet_network_id'),
      (x.checkNow, 'ztnet'),
    ])
      (AdminSection.members, t, k),
    for (final (t, k) in [
      (a.diskCard, a.perServer),
      (a.keepLast, a.retention),
      (a.keepHours, a.retention),
      (a.keepDays, a.retention),
      (a.minFree, '${a.minFreeHint} disk disco'),
      (s.cleanup.run, '${s.cleanup.about} gc'),
    ])
      (AdminSection.history, t, k),
    for (final (t, k) in [
      (a.autosave, '${a.autosaveHint} autosave'),
      (a.autostop, a.autostopHint),
      (a.crash, a.crashHint),
      (a.portTest, a.portTestHint),
    ])
      (AdminSection.sessions, t, k),
    for (final (t, k) in [(a.ratio, a.ratioHint), (a.minFiles, a.minFilesHint)])
      (AdminSection.protection, t, k),
    for (final (t, k) in [(b.newPattern, b.exLead), (b.howTitle, 'pattern'), (b.testTitle, '')])
      (AdminSection.exclusions, t, k),
    for (final (t, k) in [
      (b.enabled, b.enabledHint),
      (b.token, b.tokenHint),
      (b.chat, b.chatHint),
      (b.language, ''),
      (b.nOpen, b.announce),
      (b.nClose, b.announce),
      (b.nAlerts, '${b.announce} ${b.nAlertsD}'),
      (b.nStatus, b.announce),
      (b.coalesce, b.coalesceHint),
      (b.pushWarn, b.pushWarnHint),
      (b.topics, b.topicsHint),
      (b.sendTest, ''),
    ])
      (AdminSection.telegram, t, k),
    (AdminSection.stats, a.statsKept, a.statsKeptHint),
    for (final (t, k) in [
      (x.version, ''),
      (x.uptime, ''),
      (x.disk, ''),
      (x.http, 'minesync_addr'),
      (x.dns, '${x.dnsHint} minesync_dns_zone'),
      (x.hosts, '${x.hostsHint} minesync_hosts'),
      (x.dataDir, 'minesync_data'),
      (x.admins, 'minesync_admins'),
      (x.dl, 'minesync_dl'),
      (x.signing, x.signingHint),
      (x.tz, 'tz'),
      (x.web, 'minesync_web'),
      (x.copyDiag, ''),
    ])
      (AdminSection.system, t, k),
  ];
}

class SearchResults extends StatelessWidget {
  const SearchResults({super.key, required this.query, required this.onPick, this.head = true});

  final String query;
  final VoidCallback onPick;

  /// False where the page already has this title.
  final bool head;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = s.admin;
    final q = query.trim().toLowerCase();
    bool has(String t) => t.toLowerCase().contains(q);
    final all = searchIndex(s);
    final hits = [
      // those with the word in the name come first
      ...all.where((e) => has(e.$2)),
      ...all.where((e) => !has(e.$2) && (has(e.$3) || has(AdminPage.sectionLabel(a, e.$1)))),
    ];
    return MsStack(
      children: [
        if (head) MsSectionHead(a.searchResults),
        if (hits.isEmpty)
          MsText(a.searchNone, tone: MsTextTone.secondary)
        else
          MsList(
            children: [
              for (final (sec, t, _) in hits)
                MsListRow(
                  title: t,
                  meta: [AdminPage.sectionLabel(a, sec)],
                  leading: MsIcon(AdminPage.sectionIcon(sec)),
                  onPressed: () {
                    onPick();
                    context.go(HubRoutes.adminSection(sec));
                  },
                ),
            ],
          ),
      ],
    );
  }
}
