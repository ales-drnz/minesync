// Area Admin (`/admin/<sezione>`), impaginata come le impostazioni dell'app:
// barra laterale propria con la ricerca di un'impostazione, le sezioni con i
// loro segnali (membri, disco, server con valori propri, Telegram), i server
// e l'ultima modifica nel piede; a destra la sezione (titolo, testo, righe),
// in Generale la strip di stato (ZTNET, disco, Telegram, aggiornamenti), e la
// barra delle modifiche non salvate. I membri vedono «Area riservata agli admin».
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../router.dart';
import '../../shell/feedback.dart';
import '../../state/hub_state.dart';
import '../../widgets/page.dart';
import 'admin_data.dart';
import 'admin_widgets.dart';
import 'sections/basic_sections.dart';
import 'sections/exclusions_section.dart';
import 'sections/history_section.dart';
import 'sections/members_section.dart';
import 'sections/system_section.dart';
import 'sections/telegram_section.dart';

class AdminPage extends StatelessWidget {
  const AdminPage({super.key, this.section});

  /// null = l'area (`/admin`), che apre Generale.
  final AdminSection? section;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    if (app.me != null && !app.isAdmin) return const AdminOnly();
    return _AdminArea(section: section);
  }

  static String sectionLabel(AdminStrings s, AdminSection sec) => switch (sec) {
    AdminSection.general => s.general,
    AdminSection.members => s.members,
    AdminSection.history => s.history,
    AdminSection.sessions => s.sessions,
    AdminSection.protection => s.protection,
    AdminSection.exclusions => s.exclusions,
    AdminSection.telegram => s.telegram,
    AdminSection.stats => s.stats,
    AdminSection.system => s.system,
  };

  static MsIconData sectionIcon(AdminSection sec) => switch (sec) {
    AdminSection.general => MsIcons.gear,
    AdminSection.members => MsIcons.players,
    AdminSection.history => MsIcons.history,
    AdminSection.sessions => MsIcons.play,
    AdminSection.protection => MsIcons.shield,
    AdminSection.exclusions => MsIcons.filter,
    AdminSection.telegram => MsIcons.bell,
    AdminSection.stats => MsIcons.chart,
    AdminSection.system => MsIcons.terminal,
  };
}

class _AdminArea extends StatefulWidget {
  const _AdminArea({required this.section});

  final AdminSection? section;

  @override
  State<_AdminArea> createState() => _AdminAreaState();
}

class _AdminAreaState extends State<_AdminArea> {
  late final AdminData _data;
  final _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    _data = AdminData(HubStateScope.read(context))
      ..onSaved = _saved
      ..onSaveError = _saveError;
    _data.load();
    _data.loadDetails();
    _q.addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(_AdminArea old) {
    super.didUpdateWidget(old);
    // cambiando sezione le bozze rimaste si salvano subito
    if (old.section != widget.section) unawaited(_data.flush());
  }

  void _saved(int n) {
    if (!mounted) return;
    final s = context.s.admin;
    toast(context, s.savedTitle, text: s.savedText(n));
  }

  void _saveError(Object e) {
    if (mounted) toastError(context, e);
  }

  @override
  void dispose() {
    _data.dispose();
    _q.dispose();
    super.dispose();
  }

  AdminSection get _current => widget.section ?? AdminSection.general;

  @override
  Widget build(BuildContext context) {
    final a = context.s.admin;
    final g = PixelScope.of(context);
    return AdminScope(
      data: _data,
      child: Builder(
        builder: (context) {
          final d = AdminScope.of(context);
          final searching = _q.text.trim().isNotEmpty;
          final search = MsTextInput(
            controller: _q,
            placeholder: a.searchPlaceholder,
            semanticLabel: a.searchLabel,
          );
          // la sezione come una pagina delle impostazioni dell'app: cercando,
          // al suo posto i risultati
          final content = searching
              ? _SearchResults(query: _q.text, onPick: _q.clear)
              : MsStack(
                  gap: 16,
                  children: [
                    _sectionBody(d),
                    // i quattro riquadri di stato in Generale, sotto le sue righe
                    if (_current == AdminSection.general) const _StatusStrip(),
                  ],
                );
          // spazio per la barra delle modifiche
          final bottom = [if (d.pending > 0) SizedBox(height: g.d(72))];
          final title = widget.section == null
              ? a.title
              : AdminPage.sectionLabel(a, widget.section!);
          return LayoutBuilder(
            builder: (context, box) {
              final Widget body;
              if (box.maxWidth < g.d(820 + 64)) {
                // stretta: l'indice sopra la sezione, tutto scorre insieme
                body = PageBody(
                  title: title,
                  children: [
                    MsText.h2(a.title),
                    const _LastChange(),
                    search,
                    _Menu(current: _current, raised: false),
                    content,
                    ...bottom,
                  ],
                );
              } else {
                // la barra delle sezioni a tutta altezza a sinistra, come
                // nelle impostazioni dell'app: la ricerca in cima, le sezioni
                // e i server; la sezione nell'area che scorre
                body = Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MsSidebar(
                      raised: true,
                      width: 240,
                      semanticLabel: a.navLabel,
                      footer: const [_LastChange(sidebar: true)],
                      children: [
                        search,
                        const PixelGap(0, 4),
                        Expanded(
                          child: SingleChildScrollView(
                            child: _Menu(current: searching ? null : _current),
                          ),
                        ),
                      ],
                    ),
                    Expanded(
                      child: PageBody(title: title, children: [content, ...bottom]),
                    ),
                  ],
                );
              }
              return Stack(
                children: [
                  Positioned.fill(child: body),
                  if (d.pending > 0 || d.saving)
                    Positioned(
                      left: g.d(16),
                      right: g.d(16),
                      bottom: g.d(16),
                      child: const Align(alignment: Alignment.bottomCenter, child: _SaveBar()),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _sectionBody(AdminData d) {
    final s = context.s.admin;
    if (d.settings == null &&
        _current != AdminSection.system &&
        _current != AdminSection.telegram) {
      return MsPanel(
        child: LoadState(error: d.settingsError, title: s.loadError, onRetry: d.reloadSettings),
      );
    }
    return switch (_current) {
      AdminSection.general => const GeneralSection(),
      AdminSection.members => const MembersSection(),
      AdminSection.history => const HistorySection(),
      AdminSection.sessions => const SessionsSection(),
      AdminSection.protection => const ProtectionSection(),
      AdminSection.exclusions => const ExclusionsSection(),
      AdminSection.telegram => const TelegramSection(),
      AdminSection.stats => const StatsSection(),
      AdminSection.system => const SystemSection(),
    };
  }
}

/// «Modifiche a caldo» e l'ultima modifica: nel piede della barra delle
/// sezioni o, stretta, sotto il titolo.
class _LastChange extends StatelessWidget {
  const _LastChange({this.sidebar = false});

  final bool sidebar;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final d = AdminScope.of(context);
    final s = context.s;
    final a = s.admin;
    final ch = d.settings?.changed;
    final text = ch == null
        ? a.leadHot
        : '${a.leadHot} ${a.lastChange(ch.by, s.fmt.when(app.localTime(ch.at), app.now()))}';
    final t = MsText.small(text, tone: MsTextTone.tertiary);
    if (!sidebar) return t;
    final g = PixelScope.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: g.d(8)),
      child: t,
    );
  }
}

/// Voci cercabili: sezione e testi delle sue impostazioni, più qualche
/// parola chiave che non compare nei testi (es. «autosave»).
List<(AdminSection, String, String)> searchIndex(AdminStrings a) => [
  for (final (sec, t) in _labels(a))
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

List<(AdminSection, String)> _labels(AdminStrings a) {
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

class _SearchResults extends StatelessWidget {
  const _SearchResults({required this.query, required this.onPick});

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
    return MsPanel(
      title: a.searchLabel,
      child: hits.isEmpty
          ? MsText(a.searchNone, tone: MsTextTone.secondary)
          : MsList(
              children: [
                for (final (sec, t) in hits.take(8))
                  MsListRow(
                    title: t,
                    meta: AdminPage.sectionLabel(a, sec),
                    lead: MsIcon(AdminPage.sectionIcon(sec)),
                    onTap: () {
                      onPick();
                      context.go(HubRoutes.adminSection(sec));
                    },
                  ),
              ],
            ),
    );
  }
}

/// Menu delle sezioni e dei server.
class _Menu extends StatelessWidget {
  const _Menu({required this.current, this.raised = true});

  /// null cercando: nessuna voce piena.
  final AdminSection? current;

  /// Dentro la barra laterale (true) o, stretta, in un riquadro.
  final bool raised;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final d = AdminScope.of(context);
    final s = context.s;
    final a = s.admin;
    final disk = d.usage?.disk ?? app.hub?.disk;
    Widget? trail(AdminSection sec) {
      switch (sec) {
        case AdminSection.members:
          final n = d.members?.members.where((m) => m.authorized).length;
          return n == null ? null : MsNavTrail(text: '$n');
        case AdminSection.history:
          if (disk == null) return null;
          final tone = diskTone(disk);
          final pct = s.fmt.percentSpaced(diskUsed(disk));
          // disco quasi pieno: pillola compatta, alta come le altre voci
          return tone == MsStatusTone.ok
              ? MsNavTrail(text: pct)
              : MsCompact(child: MsPill(pct, tone: tone));
        case AdminSection.sessions || AdminSection.protection:
          final n = d.overriding(sec.slug).length;
          return n == 0 ? null : MsNavTrail(text: a.navOwn(n));
        case AdminSection.telegram:
          final t = d.telegram;
          if (t == null) return null;
          return MsNavTrail(
            text: switch (t.state) {
              TelegramState.active => a.navActive,
              TelegramState.disabled => a.pillOff,
              TelegramState.incomplete => a.tgIncomplete,
              TelegramState.error => a.pillError,
            },
          );
        default:
          return null;
      }
    }

    final g = PixelScope.of(context);
    final items = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MsSidebarSection(a.navHub),
        MsNav(
          children: [
            for (final sec in AdminSection.values)
              MsNavItem(
                label: sec == AdminSection.sessions
                    ? a.sessionsNav
                    : AdminPage.sectionLabel(a, sec),
                icon: MsIcon(AdminPage.sectionIcon(sec)),
                current: sec == current,
                trailing: trail(sec),
                onPressed: () => context.go(HubRoutes.adminSection(sec)),
              ),
          ],
        ),
        if (app.spaces.isNotEmpty) ...[
          const PixelGap(0, 8),
          MsSidebarSection(a.navServers),
          MsNav(
            children: [
              for (final sp in app.spaces)
                MsNavItem(
                  label: sp.name,
                  icon: MsTexture(textureFor(sp.id), width: g.d(16), height: g.d(16)),
                  trailing: MsNavTrail(
                    dot: sp.lock == null
                        ? MsNavDotKind.free
                        : sp.lock!.stale
                        ? MsNavDotKind.stale
                        : MsNavDotKind.play,
                  ),
                  onPressed: () => context.go(HubRoutes.server(sp.id, ServerTab.admin)),
                ),
            ],
          ),
        ],
      ],
    );
    // nella barra laterale il landmark lo dà MsSidebar
    if (raised) return items;
    return Semantics(
      container: true,
      label: a.navLabel,
      child: MsPanel(
        padding: MsPanelPadding.none,
        child: Padding(padding: EdgeInsets.all(g.d(8)), child: items),
      ),
    );
  }
}

/// Quattro riquadri: ZTNET, disco, Telegram, aggiornamenti.
class _StatusStrip extends StatelessWidget {
  const _StatusStrip();

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final d = AdminScope.of(context);
    final s = context.s;
    final a = s.admin;
    // icona centrata su titolo e testo, colorata come lo stato; la pillola
    // accanto al titolo; tutto va a capo, niente puntini
    Widget card(AdminSection sec, MsIconData icon, MsPill pill, String title, String text) =>
        MsCard(
          semanticLabel: '$title: $text',
          onTap: () => context.go(HubRoutes.adminSection(sec)),
          // nelle card alte uguali il contenuto sta al centro
          child: Align(
            alignment: Alignment.centerLeft,
            child: MsIconRow(
              icon: MsIcon(icon),
              tone: switch (pill.tone) {
                MsStatusTone.ok => MsTextTone.ok,
                MsStatusTone.warn => MsTextTone.warn,
                MsStatusTone.err => MsTextTone.err,
                MsStatusTone.info => MsTextTone.info,
                MsStatusTone.neutral => MsTextTone.secondary,
              },
              title: title,
              titleTrail: [pill],
              description: text,
            ),
          ),
        );
    final z = d.members?.ztnet;
    final admins = d.members?.members.where((m) => m.role == MemberRole.admin && m.authorized);
    final disk = d.usage?.disk ?? app.hub?.disk;
    final t = d.telegram;
    final sys = d.system;
    final cards = <Widget>[
      card(
        AdminSection.members,
        MsIcons.signal,
        switch (z?.state) {
          ZtnetState.ok => MsPill(a.pillOk, tone: MsStatusTone.ok),
          ZtnetState.error => MsPill(a.pillError, tone: MsStatusTone.err),
          _ => MsPill(a.pillOff),
        },
        a.statusZtnet,
        z == null ? '—' : a.ztnetSummary(z.members, admins?.length ?? 0),
      ),
      if (disk != null)
        card(
          AdminSection.history,
          MsIcons.disk,
          MsPill(s.fmt.percentSpaced(diskUsed(disk)), tone: diskTone(disk)),
          a.statusDisk,
          a.diskFree(s.fmt.size(disk.free)),
        ),
      card(
        AdminSection.telegram,
        MsIcons.bell,
        switch (t?.state) {
          TelegramState.active => MsPill(a.pillOk, tone: MsStatusTone.ok),
          TelegramState.error => MsPill(a.pillError, tone: MsStatusTone.err),
          TelegramState.incomplete => MsPill(a.tgIncomplete, tone: MsStatusTone.warn),
          _ => MsPill(a.pillOff),
        },
        a.statusTelegram,
        switch (t) {
          null => '—',
          TelegramStatus(state: TelegramState.disabled) => a.pillOff,
          TelegramStatus(lastSentAt: final at?) => a.tgLast(
            s.fmt.eventTime(app.localTime(at), app.now()),
          ),
          _ => a.tgNever,
        },
      ),
      card(
        AdminSection.system,
        MsIcons.download,
        switch (sys == null ? null : signingOf(sys.updates)) {
          SigningState.all => MsPill(a.pillOk, tone: MsStatusTone.ok),
          SigningState.some ||
          SigningState.unsigned => MsPill(a.pillError, tone: MsStatusTone.warn),
          _ => MsPill(a.pillOff),
        },
        a.statusUpdates,
        switch (sys == null ? null : signingOf(sys.updates)) {
          SigningState.all => a.updatesSigned(sys!.updates.length),
          SigningState.some || SigningState.unsigned => a.updatesUnsigned,
          SigningState.none => a.updatesNone,
          null => '—',
        },
      ),
    ];
    return Semantics(
      container: true,
      label: a.statusLabel,
      child: AutoGrid(minWidth: 200, equal: true, children: cards),
    );
  }
}

/// Barra in basso con le modifiche in attesa: Annulla, Salva e applica.
class _SaveBar extends StatelessWidget {
  const _SaveBar();

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final a = context.s.admin;
    final g = PixelScope.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: g.d(MsSize.maxWidth - 48)),
      child: Semantics(
        container: true,
        label: a.unsavedRegion,
        child: MsPanel(
          raised: true,
          child: MsRow(
            gap: 16,
            children: [
              MsPill(d.pending == 0 ? a.saving : a.unsaved(d.pending), tone: MsStatusTone.warn),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: g.d(520)),
                child: MsText.small(a.autosaveSoon, tone: MsTextTone.secondary),
              ),
              MsButton(
                label: a.discard,
                variant: MsButtonVariant.ghost,
                onPressed: d.saving ? null : d.discard,
              ),
              MsButton(
                label: a.saveNow,
                variant: MsButtonVariant.primary,
                icon: const MsIcon(MsIcons.save),
                loading: d.saving,
                onPressed: d.saving || d.pending == 0 ? null : d.flush,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pagina per chi non è admin: "Area riservata agli admin".
class AdminOnly extends StatelessWidget {
  const AdminOnly({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.s.shell;
    return PageBody(
      title: s.adminOnlyTitle,
      children: [
        MsEmptyState(
          title: s.adminOnlyTitle,
          text: s.adminOnlyText,
          art: const MsIcon(MsIcons.shield, size: 32),
          action: MsButton(
            label: s.backToServers,
            variant: MsButtonVariant.primary,
            icon: const MsIcon(MsIcons.server),
            onPressed: () => context.go(HubRoutes.overview),
          ),
        ),
      ],
    );
  }
}
