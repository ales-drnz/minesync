// Settings (canvas "AppSettings"): app preferences on this PC (language,
// theme, style, size, animations, start with the system, notification
// area, notifications), bandwidth limit and information. A server's
// preferences (folder, Java, memory, shutdown) are on its page.
// Changes save by themselves.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_log/ms_log.dart' show LogSystem, Logger, logDir;
import 'package:ms_protocol/ms_protocol.dart' show minesyncVersion;
import 'package:ms_ui/ms_ui.dart';

import '../app.dart';
import '../l10n/l10n.dart';
import '../platform/diagnostics.dart';
import '../state/app_state.dart';
import 'common.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

/// One settings row: label, explanation and control. The words are used
/// by the search.
final class _Item {
  const _Item(this.label, this.control, {required this.hint, this.line = MsLine.toggle});
  final String label;

  /// Subtitle: every row has one.
  final String? hint;
  final Widget control;

  /// [MsLine.text] for groups (checkboxes, choices with description): they
  /// go below the label at full width; other controls sit on the right.
  final MsLine line;

  bool get group => line == MsLine.text;

  bool matches(String q) =>
      q.isEmpty || label.toLowerCase().contains(q) || (hint?.toLowerCase().contains(q) ?? false);
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'settings search');

  /// The section shown: one page per section.
  int _section = 0;
  bool? _autostart;
  late final _kib = TextEditingController();
  late final _worlds = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    final app = AppStateScope.read(context);
    unawaited(
      app.deps.platform.autostart.enabled.then((v) {
        if (mounted) setState(() => _autostart = v);
      }),
    );
    _kib.text = '${UploadLimit.fromPrefs(app.config.prefs).kib}';
    _worlds.text = app.displayPath(app.worldsDir);
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _kib.dispose();
    _worlds.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Opens the page of section [i] from the start.
  void _go(int i) {
    setState(() => _section = i);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _setLimit(AppState app, UploadLimit l) async {
    await app.setPref('uploadLimit', l.toJson());
    final measured = (app.config.prefs[measuredUploadPref] as num?)?.toInt();
    app.session?.setUploadLimit(l.bytesPerSecond(app.session?.measuredUploadBps ?? measured));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final t = context.s.settings;
    final g = PixelScope.of(context);
    final q = _search.text.trim().toLowerCase();
    // name, subtitle (at the top of the page), icon and rows
    final sections = [
      (t.sectionHub, t.subHub, MsIcons.server, _hub(context, app)),
      (t.sectionServers, t.subServers, MsIcons.folder, _servers(context, app)),
      (t.sectionLook, t.subLook, MsIcons.sun, _look(context, app)),
      (t.sectionStartup, t.subStartup, MsIcons.window, _startup(context, app)),
      (t.sectionNotifications, t.subNotifications, MsIcons.bell, _notifications(context, app)),
      (t.network, t.subNetwork, MsIcons.signal, _network(context, app)),
      (t.info, t.subInfo, MsIcons.info, _info(context, app)),
    ];
    // one page per section; when searching, entries from all are seen
    final visible = <Widget>[];
    for (var i = 0; i < sections.length; i++) {
      if (q.isEmpty && i != _section) continue;
      final (title, _, _, items) = sections[i];
      final shown = items.where((it) => it.matches(q)).toList();
      if (shown.isEmpty) continue;
      // the section name is at the top of the page; when searching, entries
      // from several sections together keep their title
      visible.add(MsPanel(title: q.isEmpty ? null : title, child: _rows(shown)));
    }

    final search = MsTextInput(
      key: const ValueKey('settings-search'),
      controller: _search,
      focusNode: _searchFocus,
      placeholder: t.searchHint,
      semanticLabel: t.searchLabel,
      onChanged: (_) => setState(() {}),
    );
    // own sidebar, lighter than the app's: search at the top and sections
    // with an icon, the selected one filled like in the main
    // sidebar
    final nav = MsSidebar(
      raised: true,
      width: 240,
      semanticLabel: t.sectionsLabel,
      children: [
        search,
        const PixelGap(0, 8),
        for (var i = 0; i < sections.length; i++)
          MsNavItem(
            label: sections[i].$1,
            icon: MsIcon(sections[i].$3),
            current: q.isEmpty && _section == i,
            trailing: i == sections.length - 1 && app.deps.platform.updates.ready != null
                ? const MsNavTrail(dot: MsNavDotKind.play)
                : null,
            onPressed: () {
              if (_search.text.isNotEmpty) _search.clear();
              _go(i);
            },
          ),
      ],
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _searchFocus.requestFocus,
      },
      // as wide as the other pages: in a large window controls do not end up
      // far from their labels
      child: LayoutBuilder(
        builder: (context, box) {
          final panels = visible.isEmpty
              ? MsText(t.noMatch, tone: MsTextTone.secondary)
              : MsStack(gap: 16, children: visible);
          // at the top the name and subtitle of the chosen section
          final (name, sub, _, _) = sections[_section];
          final title = MsStack(
            gap: 4,
            children: [
              MsText(q.isEmpty ? name : t.searchTitle, kind: MsTextKind.h2),
              MsText(
                q.isEmpty ? sub : t.searchSub(_search.text.trim()),
                tone: MsTextTone.secondary,
              ),
            ],
          );
          // with the interface enlarged in a narrow window the index
          // disappears and everything scrolls together
          if (box.maxWidth < g.d(820) + g.d(64)) {
            return SingleChildScrollView(
              controller: _scroll,
              padding: EdgeInsets.all(g.d(24)),
              child: MsStack(
                gap: 16,
                children: [
                  title,
                  search,
                  // without the side index sections are chosen here
                  if (q.isEmpty)
                    MsSegmented<int>(
                      semanticLabel: t.sectionsLabel,
                      expand: true,
                      value: _section,
                      segments: [
                        for (var i = 0; i < sections.length; i++)
                          MsSegment(value: i, label: sections[i].$1),
                      ],
                      onChanged: _go,
                    ),
                  panels,
                ],
              ),
            );
          }
          // the sections bar at full height on the left; title, explanation and
          // section panel in the scrolling area
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              nav,
              Expanded(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: EdgeInsets.all(g.d(24)),
                  child: MsStack(gap: 16, children: [title, panels]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Rows separated by a thin line, with no margin to the panel edges.
  Widget _rows(List<_Item> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) const MsDivider(),
        _row(items[i], first: i == 0, last: i == items.length - 1),
      ],
    ],
  );

  /// Setting row like in the system settings: label and explanation on the
  /// left with all the space, the control against the right edge. Groups
  /// (checkboxes, choices with description) go below the label at full width
  /// instead of squeezing the text.
  Widget _row(_Item it, {required bool first, required bool last}) {
    if (!it.group) {
      return MsSettingRow(
        title: it.label,
        description: it.hint,
        control: it.control,
        edgeTop: first,
        edgeBottom: last,
      );
    }
    final g = PixelScope.of(context);
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : g.d(16), bottom: last ? 0 : g.d(16)),
      child: MsStack(
        gap: 12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MsText(it.label, weight: 700, lineHeight: 20),
              if (it.hint != null)
                MsText.small(it.hint!, tone: MsTextTone.secondary, lineHeight: 18),
            ],
          ),
          it.control,
        ],
      ),
    );
  }

  // --- server ---------------------------------------------------------------------

  List<_Item> _servers(BuildContext context, AppState app) {
    final t = context.s.settings;
    final g = PixelScope.of(context);
    final mem = app.defaultMemoryGb;
    return [
      _Item(
        t.worldsDir,
        hint: t.worldsDirHint,
        SizedBox(
          width: g.d(320),
          child: MsTextInput(
            key: const ValueKey('settings-worlds'),
            controller: _worlds,
            semanticLabel: t.worldsDir,
            mono: true,
            onChanged: (v) => app.setWorldsDir(v),
          ),
        ),
      ),
      _Item(
        t.defaultMemory,
        hint: t.defaultMemoryHint,
        SizedBox(
          width: g.d(320),
          child: Row(
            children: [
              SizedBox(width: g.d(56), child: MsText(t.gb(mem), weight: 700, tabular: true)),
              Expanded(
                child: MsSlider(
                  value: mem.toDouble(),
                  min: 2,
                  max: 16,
                  step: 1,
                  semanticLabel: t.defaultMemory,
                  semanticFormatter: (v) => t.gb(v.round()),
                  onChanged: (v) => app.setPref('defaultMemoryGb', v.round()),
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  // --- hub ---

  List<_Item> _hub(BuildContext context, AppState app) {
    final t = context.s.settings;
    final me = app.me;
    final hub = app.config.hub;
    final hubAddress = hub == null ? null : (Uri.tryParse(hub)?.authority ?? hub);
    return [
      _Item(
        t.hubConnection,
        // the address is in the text: on the right only the button, as tall as
        // the other controls
        hint: me != null
            ? t.hubHint(hubAddress, me.name, me.admin)
            : hubAddress != null
            ? t.notConnectedTo(hubAddress)
            : t.notConnected,
        MsButton(
          label: t.changeHub,
          size: MsButtonSize.sm,
          onPressed: app.hosting ? null : () => app.go(const FirstRunRoute()),
        ),
      ),
    ];
  }

  // --- look ---

  List<_Item> _look(BuildContext context, AppState app) {
    final t = context.s.settings;
    final p = app.config.prefs;
    final theme = app.theme;
    return [
      _Item(
        t.language,
        hint: t.languageHint,
        MsSegmented<String>(
          semanticLabel: t.language,
          value: app.config.lang ?? 'system',
          onChanged: (v) => app.setLang(parseLang(v)),
          segments: [
            MsSegment(value: 'it', label: t.italian),
            MsSegment(value: 'en', label: t.english),
            MsSegment(value: 'system', label: t.asSystem),
          ],
        ),
      ),
      _Item(
        t.theme,
        hint: t.themeHint,
        MsSegmented<String>(
          semanticLabel: t.theme,
          value: switch (p['theme']) {
            'light' => 'light',
            'system' => 'system',
            _ => 'dark',
          },
          onChanged: (v) => app.setPref('theme', v),
          segments: [
            MsSegment(value: 'dark', label: t.dark),
            MsSegment(value: 'light', label: t.light),
            MsSegment(value: 'system', label: t.asSystem),
          ],
        ),
      ),
      _Item(
        t.style,
        hint: t.styleHint,
        MsSegmented<MsPalette>(
          semanticLabel: t.style,
          value: theme.palette,
          onChanged: (v) => app.setPref('palette', v.name),
          segments: [
            MsSegment(value: MsPalette.prato, label: t.prato),
            MsSegment(value: MsPalette.abisso, label: t.abisso),
          ],
        ),
      ),
      _Item(
        t.size,
        hint: t.sizeHint,
        MsSegmented<int>(
          semanticLabel: t.size,
          value: theme.sizeStep.clamp(0, 2),
          onChanged: (v) => app.setPref('sizeStep', v),
          segments: [
            MsSegment(value: 0, label: t.sizeNormal),
            MsSegment(value: 1, label: t.sizeLarge),
            MsSegment(value: 2, label: t.sizeLarger),
          ],
        ),
      ),
      _Item(
        t.motion,
        hint: t.motionHint,
        MsSwitch(
          value: theme.reducedMotion,
          semanticLabel: t.motion,
          onChanged: (v) => app.setPref('reducedMotion', v),
        ),
      ),
    ];
  }

  // --- startup ---

  List<_Item> _startup(BuildContext context, AppState app) {
    final t = context.s.settings;
    final p = app.config.prefs;
    return [
      _Item(
        t.autostart,
        hint: t.autostartHint,
        MsSwitch(
          value: _autostart ?? false,
          semanticLabel: t.autostart,
          onChanged: _autostart == null
              ? null
              : (v) async {
                  setState(() => _autostart = v);
                  await app.deps.platform.autostart.setEnabled(v);
                },
        ),
      ),
      _Item(
        t.tray,
        hint: t.trayHint,
        MsSwitch(
          value: p['tray'] as bool? ?? true,
          semanticLabel: t.tray,
          onChanged: (v) => app.setPref('tray', v),
        ),
      ),
    ];
  }

  // --- notifications ---

  List<_Item> _notifications(BuildContext context, AppState app) {
    final t = context.s.settings;
    final notify = <(String, String, String)>[
      ('friendOpens', t.notifyFriendOpens, t.notifyFriendOpensHint),
      ('serverFree', t.notifyServerFree, t.notifyServerFreeHint),
      ('sessionProblems', t.notifySessionProblems, t.notifySessionProblemsHint),
      ('everySave', t.notifyEverySave, t.notifyEverySaveHint),
      ('update', t.notifyUpdate, t.notifyUpdateHint),
    ];
    return [
      _Item(
        t.quietInGame,
        hint: t.quietInGameHint,
        MsSwitch(
          value: app.quietInGame,
          semanticLabel: t.quietInGame,
          onChanged: (v) => app.setPref('notify.quietInGame', v ? true : null),
        ),
      ),
      // notifications as checkboxes, each with its explanation below
      _Item(
        t.notifications,
        hint: t.notificationsHint,
        line: MsLine.text,
        AutoGrid(
          minWidth: 316,
          gap: 12,
          children: [
            for (final (k, label, hint) in notify)
              MsCheckbox(
                value: app.notifyPref(k),
                label: label,
                description: hint,
                onChanged: (v) => app.setPref('notify.$k', v),
              ),
          ],
        ),
      ),
    ];
  }

  // --- network ------------------------------------------------------------------------------

  List<_Item> _network(BuildContext context, AppState app) {
    final t = context.s.settings;
    final l = UploadLimit.fromPrefs(app.config.prefs);
    final measured =
        app.session?.measuredUploadBps ?? (app.config.prefs[measuredUploadPref] as num?)?.toInt();
    final g = PixelScope.of(context);
    return [
      _Item(
        t.prefetch,
        hint: t.prefetchHint,
        MsSwitch(
          value: app.config.prefs['prefetch'] != false,
          semanticLabel: t.prefetch,
          // on is the default: only off is saved
          onChanged: (v) => app.setPref('prefetch', v ? null : false),
        ),
      ),
      _Item(
        t.bandwidth,
        hint: t.bandwidthHint,
        line: MsLine.text,
        MsRadioGroup<UploadLimitMode>(
          semanticLabel: t.bandwidthLabel,
          value: l.mode,
          onChanged: (m) => _setLimit(app, l.copyWith(mode: m)),
          options: [
            MsRadioOption(
              value: UploadLimitMode.auto,
              title: t.bwAuto,
              description: t.bwAutoMeta(
                measured == null
                    ? null
                    : context.s.fmt.size(measured * UploadLimit.autoShare ~/ 100),
              ),
            ),
            MsRadioOption(
              value: UploadLimitMode.percent,
              title: t.bwPercent,
              description: t.bwPercentMeta(l.percent),
            ),
            MsRadioOption(
              value: UploadLimitMode.fixed,
              title: t.bwFixed,
              description: t.bwFixedMeta(l.kib),
            ),
            MsRadioOption(value: UploadLimitMode.none, title: t.bwNone, description: t.bwNoneMeta),
          ],
        ),
      ),
      // the mode controls sit outside the group rows: inside an MsRadioGroup
      // row they do not receive focus
      if (l.mode == UploadLimitMode.percent)
        _Item(
          t.bwPercent,
          hint: t.bwPercentHint,
          SizedBox(
            width: g.d(260),
            child: MsRow(
              wrap: false,
              gap: 8,
              children: [
                Expanded(
                  child: MsSlider(
                    value: l.percent.toDouble(),
                    min: 10,
                    max: 100,
                    step: 5,
                    semanticLabel: t.bwPercent,
                    semanticFormatter: (v) => '${v.round()}%',
                    onChanged: (v) => _setLimit(app, l.copyWith(percent: v.round())),
                  ),
                ),
                MsText.small('${l.percent}%', tabular: true),
              ],
            ),
          ),
        ),
      if (l.mode == UploadLimitMode.fixed)
        _Item(
          t.kibLabel,
          hint: t.kibHint,
          MsRow(
            wrap: false,
            gap: 8,
            children: [
              SizedBox(
                width: g.d(110),
                child: MsTextInput(
                  controller: _kib,
                  mono: true,
                  semanticLabel: t.kibLabel,
                  keyboardType: TextInputType.number,
                  onChanged: (v) {
                    final n = int.tryParse(v.trim());
                    if (n != null && n > 0) unawaited(_setLimit(app, l.copyWith(kib: n)));
                  },
                ),
              ),
              MsText.small(t.kibUnit),
            ],
          ),
        ),
    ];
  }

  // --- info -----------------------------------------------------------------------------------

  List<_Item> _info(BuildContext context, AppState app) {
    final t = context.s.settings;
    final up = app.deps.platform.updates;
    final ready = up.ready;
    final os = Platform.operatingSystem;
    final env = app.deps.env;
    // app data in the header of «Copy diagnostic info» and of the package
    final extra = {
      'hub': '${app.config.hub ?? '-'} (${app.hub?.version ?? '?'})',
      'connection': app.connection.name,
      'servers': '${app.spaces.length}, linked ${app.config.links.length}',
      if (app.session != null) 'game session': '${app.session!.space} ${app.session!.phase.name}',
    };
    final toasts = ToastScope.of(context);
    return [
      _Item(
        'MineSync $minesyncVersion',
        hint: t.platform(os),
        // the logo is already in the title bar: here only the ready update, if
        // any
        ready == null
            ? const SizedBox.shrink()
            : MsRow(
                gap: 8,
                children: [
                  MsChip(t.ready(ready), tone: MsChipTone.update),
                  MsButton(
                    label: t.restartUpdate,
                    variant: MsButtonVariant.primary,
                    icon: const MsIcon(MsIcons.refresh),
                    onPressed: app.hosting ? null : up.restart,
                  ),
                ],
              ),
      ),
      _Item(
        t.updates,
        hint: t.updatesHint,
        MsRow(
          gap: 8,
          children: [
            if (ready == null) MsPill(t.upToDate, tone: MsStatusTone.ok),
            MsButton(
              label: t.checkNow,
              size: MsButtonSize.sm,
              // searched by hand: if there is a version the dialog opens
              // even if it had been postponed
              onPressed: app.config.hub == null
                  ? null
                  : () async {
                      await up.check(Uri.parse(app.config.hub!));
                      app.requestUpdatePrompt(explicit: true);
                    },
            ),
          ],
        ),
      ),
      _Item(
        t.diagnostics,
        hint: t.diagnosticsHint,
        MsButton(
          label: t.copyDiagnostics,
          size: MsButtonSize.sm,
          icon: const MsIcon(MsIcons.copy),
          onPressed: () {
            final text = copyableDetails(env: env, extra: extra, title: 'Diagnostics');
            unawaited(Clipboard.setData(ClipboardData(text: text)));
            toasts.show(MsToastData(title: context.s.actions.copied, tone: MsToastTone.ok));
          },
        ),
      ),
      _Item(
        t.logs,
        hint: t.logsHint,
        MsRow(
          gap: 8,
          children: [
            MsButton(
              label: t.openLogs,
              size: MsButtonSize.sm,
              icon: const MsIcon(MsIcons.folder),
              onPressed: () => unawaited(openFolder(LogSystem.current?.dir ?? logDir(env))),
            ),
            MsButton(
              label: t.exportBundle,
              size: MsButtonSize.sm,
              icon: const MsIcon(MsIcons.download),
              onPressed: () async {
                try {
                  final path = await exportDiagnostics(env: env, extra: extra);
                  toasts.show(
                    MsToastData(title: t.exported(app.displayPath(path)), tone: MsToastTone.ok),
                  );
                  await openFolder(File(path).parent.path);
                } on Object catch (e, st) {
                  Logger('diagnostics').warning('export failed', e, st);
                  toasts.show(MsToastData(title: t.exportFailed, tone: MsToastTone.err));
                }
              },
            ),
          ],
        ),
      ),
    ];
  }
}
