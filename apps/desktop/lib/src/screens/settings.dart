// Impostazioni (canvas "AppSettings"): preferenze dell'app su questo PC
// (lingua, tema, stile, dimensione, animazioni, avvio con il sistema, area
// di notifica, notifiche), limite di banda e informazioni. Le preferenze di
// un server (cartella, Java, memoria, spegnimento) sono nella sua pagina.
// Le modifiche si salvano da sole.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_l10n/ms_l10n.dart' show parseLang;
import 'package:ms_ui/ms_ui.dart';

import 'package:ms_log/ms_log.dart' show LogSystem, Logger, logDir;

import '../app.dart';
import '../platform/diagnostics.dart';
import '../l10n/l10n.dart';
import '../state/app_state.dart';
import 'common.dart' show AutoGrid;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

/// Una riga delle impostazioni: etichetta, spiegazione e controllo. Le
/// parole servono alla ricerca.
final class _Item {
  const _Item(this.label, this.control, {required this.hint, this.line = MsLine.toggle});
  final String label;

  /// Sottotitolo: ogni riga ne ha uno.
  final String? hint;
  final Widget control;

  /// [MsLine.text] per i gruppi (caselle, scelte con descrizione): vanno
  /// sotto l'etichetta a tutta larghezza; gli altri controlli stanno a destra.
  final MsLine line;

  bool get group => line == MsLine.text;

  bool matches(String q) =>
      q.isEmpty || label.toLowerCase().contains(q) || (hint?.toLowerCase().contains(q) ?? false);
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'settings search');

  /// La sezione mostrata: una pagina per sezione.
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

  /// Apre la pagina della sezione [i] dall'inizio.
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
    // le voci generali divise per argomento: hub, aspetto, avvio, notifiche
    final gen = _general(context, app);
    // nome, sottotitolo (in testa alla pagina), icona e righe
    final sections = [
      (t.sectionHub, t.subHub, MsIcons.server, gen.sublist(0, 1)),
      (t.sectionServers, t.subServers, MsIcons.folder, _servers(context, app)),
      (t.sectionLook, t.subLook, MsIcons.sun, gen.sublist(1, 6)),
      (t.sectionStartup, t.subStartup, MsIcons.window, gen.sublist(6, 8)),
      (t.sectionNotifications, t.subNotifications, MsIcons.bell, gen.sublist(8)),
      (t.network, t.subNetwork, MsIcons.signal, _network(context, app)),
      (t.info, t.subInfo, MsIcons.info, _info(context, app)),
    ];
    // una pagina per sezione; cercando si vedono le voci di tutte
    final visible = <Widget>[];
    for (var i = 0; i < sections.length; i++) {
      if (q.isEmpty && i != _section) continue;
      final (title, _, _, items) = sections[i];
      final shown = items.where((it) => it.matches(q)).toList();
      if (shown.isEmpty) continue;
      // il nome della sezione sta in testa alla pagina; cercando, le voci di
      // più sezioni insieme tengono il loro titolo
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
    // barra laterale propria, più chiara di quella dell'app: la ricerca in
    // cima e le sezioni con l'icona, la selezionata piena come nella barra
    // principale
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
      // larga come le altre pagine: in una finestra grande i controlli non
      // finiscono lontani dalle loro etichette
      child: LayoutBuilder(
        builder: (context, box) {
          final panels = visible.isEmpty
              ? MsText(t.noMatch, tone: MsTextTone.secondary)
              : MsStack(gap: 16, children: visible);
          // in testa il nome e il sottotitolo della sezione scelta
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
          // con l'interfaccia ingrandita in una finestra stretta l'indice
          // sparisce e scorre tutto insieme
          if (box.maxWidth < g.d(820) + g.d(64)) {
            return SingleChildScrollView(
              controller: _scroll,
              padding: EdgeInsets.all(g.d(24)),
              child: MsStack(
                gap: 16,
                children: [
                  title,
                  search,
                  // senza l'indice laterale le sezioni si scelgono qui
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
          // la barra delle sezioni a tutta altezza a sinistra; titolo,
          // spiegazione e pannello della sezione nell'area che scorre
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

  /// Righe separate da un filo, senza margine verso i bordi del pannello.
  Widget _rows(List<_Item> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) const MsDivider(),
        _row(items[i], first: i == 0, last: i == items.length - 1),
      ],
    ],
  );

  /// Riga di impostazione come nelle impostazioni di sistema: etichetta e
  /// spiegazione a sinistra con tutto lo spazio, il controllo contro il
  /// bordo destro. I gruppi (caselle, scelte con descrizione) vanno sotto
  /// l'etichetta a tutta larghezza invece di stringere il testo.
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

  // --- generali -----------------------------------------------------------------------

  List<_Item> _general(BuildContext context, AppState app) {
    final t = context.s.settings;
    final p = app.config.prefs;
    final theme = app.theme;
    final me = app.me;
    final hub = app.config.hub;
    final hubAddress = hub == null ? null : (Uri.tryParse(hub)?.authority ?? hub);
    final notify = <(String, String, String)>[
      ('friendOpens', t.notifyFriendOpens, t.notifyFriendOpensHint),
      ('serverFree', t.notifyServerFree, t.notifyServerFreeHint),
      ('sessionProblems', t.notifySessionProblems, t.notifySessionProblemsHint),
      ('everySave', t.notifyEverySave, t.notifyEverySaveHint),
      ('update', t.notifyUpdate, t.notifyUpdateHint),
    ];
    return [
      _Item(
        t.hubConnection,
        // l'indirizzo sta nel testo: a destra solo il pulsante, alto come gli
        // altri controlli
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
      _Item(
        t.quietInGame,
        hint: t.quietInGameHint,
        MsSwitch(
          value: app.quietInGame,
          semanticLabel: t.quietInGame,
          onChanged: (v) => app.setPref('notify.quietInGame', v ? true : null),
        ),
      ),
      // le notifiche come caselle, ciascuna con la sua spiegazione sotto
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

  // --- rete ---------------------------------------------------------------------------------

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
          // acceso è il predefinito: si salva solo lo spento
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
                    : context.s.common.sizeBytes(measured * UploadLimit.autoShare ~/ 100),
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
      // i controlli del modo stanno fuori dalle righe del gruppo: dentro una
      // riga di MsRadioGroup non ricevono il fuoco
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
    // dati dell'app nell'intestazione di «Copia» e del pacchetto
    final extra = {
      'hub': '${app.config.hub ?? '-'} (${app.hub?.version ?? '?'})',
      'connessione': app.connection.name,
      'server': '${app.spaces.length}, collegati ${app.config.links.length}',
      if (app.session != null)
        'sessione di gioco': '${app.session!.space} ${app.session!.phase.name}',
    };
    final toasts = ToastScope.of(context);
    return [
      _Item(
        'MineSync $appVersion',
        hint: t.platform(os),
        // il logo sta già nella barra del titolo: qui solo l'aggiornamento
        // pronto, se c'è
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
              // cercato a mano: se c'è una versione il dialogo si apre anche se
              // era stata rimandata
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
            final text = copyableDetails(env: env, extra: extra, title: 'Diagnostica');
            unawaited(Clipboard.setData(ClipboardData(text: text)));
            toasts.show(MsToastData(title: t.copied, tone: MsToastTone.ok));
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
                  Logger('diagnostics').warning('esportazione non riuscita', e, st);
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
