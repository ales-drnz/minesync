// Settings of the app on this PC, one section at a time: a file each in
// settings/, that gives the rows. Changes save by themselves. The preferences of
// a server (folder, Java, memory, shutdown) are on its page.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';
import 'common.dart';
import 'settings/about.dart';
import 'settings/appearance.dart';
import 'settings/hub.dart';
import 'settings/network.dart';
import 'settings/notifications.dart';
import 'settings/servers.dart';
import 'settings/startup.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'settings search');
  final _scroll = ScrollController();
  final _sizeRow = GlobalKey();
  int _section = 0;

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Opens the page of section [i] from the start.
  void _go(int i) {
    _search.clear();
    setState(() => _section = i);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Changes the interface size with its own row still under the eyes: the page
  /// scrolls by as much as the row would move.
  Future<void> _setSize(AppState app, int step) {
    double? top() => switch (_sizeRow.currentContext?.findRenderObject()) {
      final RenderBox box when box.attached => box.localToGlobal(Offset.zero).dy,
      _ => null,
    };
    final before = top();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final after = top();
      if (before == null || after == null || !_scroll.hasClients) return;
      final p = _scroll.position;
      p.jumpTo((p.pixels + after - before).clamp(p.minScrollExtent, p.maxScrollExtent));
    });
    return app.setSizeStep(step);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final t = context.s.settings;
    // name, line under it, icon and rows
    final sections = [
      (t.sectionHub, t.subHub, MsIcons.server, hubRows(context, app)),
      (t.sectionServers, t.subServers, MsIcons.folder, serverRows(context, app)),
      (
        t.sectionLook,
        t.subLook,
        MsIcons.sun,
        appearanceRows(context, app, sizeKey: _sizeRow, onSize: (step) => _setSize(app, step)),
      ),
      (t.sectionStartup, t.subStartup, MsIcons.window, startupRows(context, app)),
      (t.sectionNotifications, t.subNotifications, MsIcons.bell, notificationRows(context, app)),
      (t.network, t.subNetwork, MsIcons.signal, networkRows(context, app)),
      (t.info, t.subInfo, MsIcons.info, aboutRows(context, app)),
    ];
    final words = _search.text.trim();
    final found = [
      for (final (title, _, _, rows) in sections)
        if (rows.where((r) => _matches(r, words)).toList() case final rows when rows.isNotEmpty)
          (title, rows),
    ];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _searchFocus.requestFocus,
      },
      child: SingleChildScrollView(
        controller: _scroll,
        padding: EdgeInsets.all(pagePadding(context)),
        child: MsStack(
          gap: 24,
          children: [
            MsPageHead(title: t.title, text: t.intro),
            MsSectionedPage<int>(
              semanticLabel: t.sectionsLabel,
              // while searching no section is the current one
              value: words.isEmpty ? _section : -1,
              sections: [
                for (final (i, (name, sub, icon, _)) in sections.indexed)
                  MsPageSection(
                    value: i,
                    label: name,
                    icon: icon,
                    text: sub,
                    // the version ready to install
                    figure: i == sections.length - 1 ? app.deps.platform.updates.ready : null,
                  ),
              ],
              onChanged: _go,
              search: MsTextInput(
                key: const ValueKey('settings-search'),
                controller: _search,
                focusNode: _searchFocus,
                icon: MsIcons.search,
                placeholder: t.searchHint,
                semanticLabel: t.searchLabel,
                onChanged: (_) => setState(() {}),
              ),
              child: words.isEmpty
                  ? MsList(key: ValueKey(_section), children: sections[_section].$4)
                  : found.isEmpty
                  ? MsEmptyState(icon: MsIcons.search, title: t.noMatch, text: t.noMatchText(words))
                  : MsStack(
                      gap: 24,
                      children: [
                        for (final (title, rows) in found)
                          MsStack(
                            gap: 0,
                            children: [
                              MsSectionHead(title),
                              MsList(children: rows),
                            ],
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static bool _matches(MsSettingRow row, String words) =>
      '${row.title} ${row.description}'.toLowerCase().contains(words.toLowerCase());
}
