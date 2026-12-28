// Search of a setting among all the sections.

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../router.dart';
import 'admin_page.dart';

/// Searchable entries: section and the texts of its settings, plus a few
/// keywords that do not appear in the texts (e.g. «autosave»).
List<(AdminSection, String, String)> searchIndex(AdminStrings a) => [
  for (final (sec, t) in searchLabels(a))
    (
      sec,
      t,
      switch (t) {
        _ when t == a.autosave => 'autosave',
        _ when t == a.manual => 'gc',
        _ when t == a.minFree => 'disk disco',
        _ when t == a.access.trust => 'ztnet',
        _ => '',
      },
    ),
];

List<(AdminSection, String)> searchLabels(AdminStrings a) {
  final x = a.access;
  final b = a.bot;
  return [
    for (final t in [a.nameLabel, a.langLabel]) (AdminSection.general, t),
    for (final t in [x.trust, x.refresh, x.ztUrl, x.ztToken, x.ztNetwork, x.checkNow])
      (AdminSection.members, t),
    for (final t in [a.keepLast, a.keepHours, a.keepDays, a.minFree, a.manual, a.perServer])
      (AdminSection.history, t),
    for (final t in [a.autosave, a.autostop, a.crash, a.portTest]) (AdminSection.sessions, t),
    for (final t in [a.ratio, a.minFiles]) (AdminSection.protection, t),
    for (final t in [b.exTitle, b.testTitle, b.newPattern]) (AdminSection.exclusions, t),
    for (final t in [
      b.enabled,
      b.token,
      b.chat,
      b.language,
      b.announce,
      b.coalesce,
      b.pushWarn,
      b.topics,
      b.sendTest,
    ])
      (AdminSection.telegram, t),
    (AdminSection.stats, a.statsKept),
    for (final t in [
      x.version,
      x.uptime,
      x.http,
      x.dns,
      x.hosts,
      x.dataDir,
      x.admins,
      x.signing,
      x.tz,
      x.web,
    ])
      (AdminSection.system, t),
  ];
}

class SearchResults extends StatelessWidget {
  const SearchResults({super.key, required this.query, required this.onPick});

  final String query;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final a = context.s.admin;
    final q = query.trim().toLowerCase();
    final hits = [
      for (final (sec, t, keys) in searchIndex(a))
        if (t.toLowerCase().contains(q) ||
            keys.contains(q) ||
            AdminPage.sectionLabel(a, sec).toLowerCase().contains(q))
          (sec, t),
    ];
    return MsStack(
      children: [
        MsSectionHead(a.searchLabel),
        if (hits.isEmpty)
          MsText(a.searchNone, tone: MsTextTone.secondary)
        else
          MsList(
            children: [
              for (final (sec, t) in hits.take(8))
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
