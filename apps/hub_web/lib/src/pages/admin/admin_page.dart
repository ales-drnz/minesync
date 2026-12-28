// Admin area (`/admin/<section>`), laid out like the app's settings: its own
// sidebar with the search for a setting, the sections with their signals
// (members, disk, servers with own values, Telegram), the servers and the last
// change in the footer; on the right the section (title, text, rows), in
// General the status strip (ZTNET, disk, Telegram, updates), and the unsaved
// changes bar. Members see «Admins only».
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../router.dart';
import '../../shell/feedback.dart';
import '../../state/hub_state.dart';
import '../../widgets/page.dart';
import 'admin_data.dart';
import 'menu.dart';
import 'save_bar.dart';
import 'search.dart';
import 'sections/basic_sections.dart';
import 'sections/exclusions_section.dart';
import 'sections/history_section.dart';
import 'sections/members_section.dart';
import 'sections/system_section.dart';
import 'sections/telegram_section.dart';
import 'status_strip.dart';
import 'widgets/section_load.dart';

class AdminPage extends StatelessWidget {
  const AdminPage({super.key, this.section});

  /// null = the area (`/admin`), which opens General.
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
    // when the section changes the remaining drafts are saved right away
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
          // the section like an app settings page: when searching, the results
          // take its place
          final content = searching
              ? SearchResults(query: _q.text, onPick: _q.clear)
              : MsStack(
                  gap: 16,
                  children: [
                    _sectionBody(d),
                    // the four status boxes in General, below its rows
                    if (_current == AdminSection.general) const StatusStrip(),
                  ],
                );
          // room for the changes bar
          final bottom = [if (d.pending > 0) SizedBox(height: g.d(72))];
          final title = widget.section == null
              ? a.title
              : AdminPage.sectionLabel(a, widget.section!);
          return LayoutBuilder(
            builder: (context, box) {
              final Widget body;
              if (box.maxWidth < g.d(820 + 64)) {
                // narrow: the index above the section, everything scrolls
                // together
                body = PageBody(
                  title: title,
                  children: [
                    MsText.h2(a.title),
                    const _LastChange(),
                    search,
                    AdminMenu(current: _current, raised: false),
                    content,
                    ...bottom,
                  ],
                );
              } else {
                // the sections bar at full height on the left, like in the app
                // settings: search on top, sections and servers; the section in
                // the scrolling area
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
                            child: AdminMenu(current: searching ? null : _current),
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
                      child: const Align(alignment: Alignment.bottomCenter, child: SaveBar()),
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
        child: SectionLoad(error: d.settingsError, title: s.loadError, onRetry: d.reloadSettings),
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

/// «Changes apply immediately, with no restart.» and the last change: in the
/// footer of the sections bar or, when narrow, below the title.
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

/// Page for non-admins: «Admins only».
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
