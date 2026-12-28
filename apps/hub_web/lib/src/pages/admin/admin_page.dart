// Admin area (`/admin/<section>`), laid out like the app's settings: the search
// for a setting, the sections with their figures and the servers at the left;
// the rows of the section at the right, in General also the status (ZTNET, disk,
// Telegram, updates); the bar of the unsaved changes at the bottom, the same in
// every section. Members see «Admins only».
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../router.dart';
import '../../widgets/feedback.dart';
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
  late final AppLifecycleListener _life;

  // kept for what must be said after the area is gone
  late ToastScopeState _toasts;
  late WebStrings _s;

  late final HubState _app;

  /// The question before leaving, while it is on the screen.
  Future<bool>? _asking;
  bool _leaving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _toasts = ToastScope.of(context);
    _s = context.s;
  }

  @override
  void initState() {
    super.initState();
    _app = HubStateScope.read(context)..askBeforeLeaving = _askBeforeLeaving;
    _data = AdminData(_app)
      ..onSaved = _saved
      ..onSaveError = _saveError;
    _data
      ..addListener(_onData)
      ..load();
    _data.loadDetails();
    _q.addListener(() => setState(() {}));
    // the tab is hidden or closed: do not wait for the autosave
    _life = AppLifecycleListener(onHide: _data.flush);
  }

  @override
  void didUpdateWidget(_AdminArea old) {
    super.didUpdateWidget(old);
    // when the section changes the remaining drafts are saved right away
    if (old.section != widget.section) unawaited(_data.flush());
  }

  void _onData() => _app.platform.askBeforeClosing(_data.pending + _data.invalid > 0);

  /// The other changes are saved when the area closes.
  Future<bool> _askBeforeLeaving() async {
    if (_data.invalid == 0) return true;
    return _leaving = await (_asking ??= _ask().whenComplete(() => _asking = null));
  }

  Future<bool> _ask() async {
    final a = context.s.admin;
    final yes = await showMsDialog<bool>(
      context: context,
      builder: (context) => MsDialog(
        title: a.leaveTitle,
        icon: MsIcons.warn,
        tone: MsDialogTone.warn,
        onDismiss: () => Navigator.of(context).pop(false),
        body: MsText(a.leaveText(_data.invalid)),
        actions: [
          MsButton(label: a.leave, onPressed: () => Navigator.of(context).pop(true)),
          MsButton(
            label: a.stay,
            variant: MsButtonVariant.primary,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
    return yes ?? false;
  }

  void _saved(int n) {
    if (!mounted) return;
    final s = context.s.admin;
    toast(context, s.savedTitle, detail: s.savedText(n));
  }

  void _saveError(Object e) => _toasts.show(
    MsToastData(errorText(_s, e), detail: mounted ? null : _s.admin.leftUnsaved, error: true),
  );

  @override
  void dispose() {
    _life.dispose();
    _app
      ..askBeforeLeaving = null
      ..platform.askBeforeClosing(false);
    // no question where the area closes by itself: no admin any more
    if (_data.invalid > 0 && !_leaving) {
      final (toasts, a) = (_toasts, _s.admin);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => toasts.show(MsToastData(a.leftUnsaved, detail: a.toFix(_data.invalid), error: true)),
      );
    }
    _data.dispose();
    _q.dispose();
    super.dispose();
  }

  AdminSection get _current => widget.section ?? AdminSection.general;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = s.admin;
    return AdminScope(
      data: _data,
      child: Builder(
        builder: (context) {
          final app = HubStateScope.of(context);
          final d = AdminScope.of(context);
          final phone = MsTheme.phoneOf(context);
          final searching = _q.text.trim().isNotEmpty;
          final change = d.settings?.changed;
          final servers = serverLinks(context);
          final g = PixelScope.of(context);
          // where it would leave no room for the page, the bar goes after the
          // rows and scrolls with them
          final low =
              MediaQuery.sizeOf(context).height <
              MediaQuery.textScalerOf(context).scale(g.d(phone ? 480 : 240));
          final unsaved = d.pending + d.invalid > 0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: PageBody(
                  title: widget.section == null
                      ? a.title
                      : AdminPage.sectionLabel(a, widget.section!),
                  children: [
                    MsPageHead(
                      title: a.title,
                      text: [
                        a.leadHot,
                        if (change != null)
                          a.lastChange(change.by, s.fmt.when(app.localTime(change.at), app.now())),
                      ].join(' '),
                    ),
                    MsSectionedPage<AdminSection?>(
                      semanticLabel: a.navLabel,
                      sections: [
                        ...adminSections(context),
                        // on a phone the select has to name what is shown
                        if (searching && phone)
                          MsPageSection(value: null, label: a.searchResults, icon: MsIcons.search),
                      ],
                      // while searching, the results take the place of the section
                      value: searching ? null : _current,
                      onChanged: (sec) {
                        if (sec == null) return;
                        _q.clear();
                        context.go(HubRoutes.adminSection(sec));
                      },
                      search: MsTextInput(
                        controller: _q,
                        icon: MsIcons.search,
                        placeholder: a.searchLabel,
                        semanticLabel: a.searchLabel,
                      ),
                      trailing: phone ? const [] : servers,
                      child: MsStack(
                        gap: 32,
                        children: [
                          if (searching)
                            SearchResults(query: _q.text, head: !phone, onPick: _q.clear)
                          else ...[
                            if (_current == AdminSection.general) const StatusStrip(),
                            _sectionBody(d),
                          ],
                          if (unsaved && low) const SaveBar(),
                          if (phone && servers.isNotEmpty)
                            MsNavColumn(semanticLabel: a.navServers, children: servers),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (unsaved && !low)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    // the column of the sections and its gap, as in
                    // MsSectionedPage
                    g.d(phone ? 16 : 32 + (MsTheme.stackOf(context) ? 208 + 24 : 240 + 32)),
                    g.d(8),
                    g.d(phone ? 16 : 32),
                    g.d(16),
                  ),
                  child: const SaveBar(),
                ),
            ],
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
      return SectionLoad(error: d.settingsError, title: s.loadError, onRetry: d.reloadSettings);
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
          icon: MsIcons.lock,
          action: MsButton(
            label: s.backToServers,
            variant: MsButtonVariant.primary,
            icon: MsIcons.server,
            onPressed: () => context.go(HubRoutes.overview),
          ),
        ),
      ],
    );
  }
}
