// Mods tab: what is on the server, with the detail of a mod beside the list
// (version, loader, authors, site opened in a new tab, license), or what the
// players need to join.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show ModRow, modTitle;

import '../../../api/pack_file.dart';
import '../../../l10n/l10n.dart';
import '../../../router.dart';
import '../../../state/hub_state.dart';
import '../../../state/retry_when_online.dart';
import '../../../widgets/lazy_rows.dart';
import '../widgets/list_detail.dart';
import '../widgets/load_state.dart';
import '../widgets/tab_head.dart';
import 'mod_detail.dart';
import 'pack_view.dart';

enum ModSort { name, size, recent }

enum ModFilter { all, server, client, disabled, bare, changed }

class ModsTab extends StatefulWidget {
  const ModsTab({super.key, required this.space, this.open});
  final SpaceSummary space;

  /// File of the mod in the address.
  final String? open;

  @override
  State<ModsTab> createState() => _ModsTabState();
}

class _ModsTabState extends State<ModsTab> with RetryWhenOnline, DetailInAddress {
  late Future<ModList> _list;
  late Future<(ClientPack, PackFile?)> _pack;
  final _query = TextEditingController();
  var _sort = ModSort.name;
  var _filter = ModFilter.all;
  bool _closed = false;
  bool _packView = false;

  @override
  void initState() {
    super.initState();
    _load();
    _query.addListener(() => setState(() {}));
  }

  void _load() {
    final api = HubStateScope.read(context).api;
    _list = watched(api.mods(widget.space.id));
    _pack = watched(() async {
      final p = await api.pack(widget.space.id);
      // the pack file is only needed for each mod's side
      final file = p.available
          ? await api.packFile(widget.space.id).catchError((Object _) => null)
          : null;
      return (p, file);
    }());
  }

  @override
  void retryFailed() => _load();

  @override
  void didUpdateWidget(ModsTab old) {
    super.didUpdateWidget(old);
    if (old.space.headDigest != widget.space.headDigest) setState(_load);
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MsStack(
    gap: 24,
    children: [
      TabHead(space: widget.space, title: context.s.server.tabMods),
      FutureBuilder<(ClientPack, PackFile?)>(
        future: _pack,
        builder: (context, pack) => FutureBuilder<ModList>(
          future: _list,
          builder: (context, list) {
            if (!list.hasData) {
              return LoadState(error: list.error, onRetry: () => setState(_load));
            }
            return _views(context, list.data!, pack);
          },
        ),
      ),
    ],
  );

  Widget _views(BuildContext context, ModList list, AsyncSnapshot<(ClientPack, PackFile?)> pack) {
    final s = context.s;
    final v = s.server;
    final w = widget.space.world;
    // without the icons both fit
    final phone = MsTheme.phoneOf(context);
    if (list.mods.isEmpty &&
        widget.space.profile == Profile.minecraft &&
        w != null &&
        (w.loader == null || w.loader == Loader.vanilla)) {
      return VanillaState(space: widget.space);
    }
    return MsStack(
      gap: 24,
      children: [
        MsSegmented<bool>(
          semanticLabel: v.viewLabel,
          value: _packView,
          segments: [
            MsSegment(value: false, label: v.viewMods, icon: phone ? null : MsIcons.server),
            MsSegment(value: true, label: s.pack.title, icon: phone ? null : MsIcons.players),
          ],
          onChanged: (p) => setState(() => _packView = p),
        ),
        if (!_packView)
          _installed(context, list, pack.data?.$2?.byFile ?? const {})
        else if (pack.data case (final p, _))
          PackView(space: widget.space, pack: p)
        else
          LoadState(title: s.pack.loadError, error: pack.error, onRetry: () => setState(_load)),
      ],
    );
  }

  static String _title(ModInfo m) => modTitle(m.name ?? m.file);

  static bool _found(ModInfo m, String q) =>
      [m.file, ?m.name, ...m.authors].any((t) => t.toLowerCase().contains(q));

  Widget _installed(BuildContext context, ModList list, Map<String, PackEntry> byFile) {
    final s = context.s;
    final v = s.server;
    final f = s.fmt;
    final mods = list.mods;
    if (mods.isEmpty) {
      return MsEmptyState(icon: MsIcons.mods, title: v.noModsTitle, text: v.noModsText);
    }
    PackEntry? entry(ModInfo m) => byFile[m.file.toLowerCase()];
    bool keep(ModFilter k, ModInfo m) => switch (k) {
      ModFilter.all => true,
      ModFilter.server => entry(m)?.side == 'server',
      ModFilter.client => entry(m)?.side == 'client',
      ModFilter.disabled => entry(m)?.disabled ?? false,
      ModFilter.bare => m.bare,
      ModFilter.changed => m.changed,
    };
    final filters = [
      for (final k in ModFilter.values)
        if (mods.where((m) => keep(k, m)).length case final n when n > 0) (k, n),
    ];
    final filter = filters.any((e) => e.$1 == _filter) ? _filter : ModFilter.all;
    final q = _query.text.trim().toLowerCase();
    final shown = mods.where((m) => keep(filter, m) && _found(m, q)).toList()
      ..sort(
        (a, b) => switch (_sort) {
          ModSort.name => _title(a).toLowerCase().compareTo(_title(b).toLowerCase()),
          ModSort.size => b.size.compareTo(a.size),
          ModSort.recent => (b.since ?? 0).compareTo(a.since ?? 0),
        },
      );
    final phone = MsTheme.phoneOf(context);
    final opened = mods.where((m) => m.file == widget.open).firstOrNull;
    final address = HubRoutes.server(widget.space.id, ServerTab.mods);
    final sel = _closed ? null : opened ?? shown.firstOrNull;
    final rows = shown.isEmpty
        ? MsText(v.noMatch, tone: MsTextTone.secondary)
        : LazyRows(
            count: shown.length,
            row: (context, i) {
              final m = shown[i];
              final e = entry(m);
              return ModRow(
                name: _title(m),
                version: m.version,
                side: e?.side,
                notes: [
                  m.file,
                  if (m.bare) v.noMetaShort,
                  if (e?.optional ?? false) s.pack.optional,
                ],
                enabled: !(e?.disabled ?? false),
                leading: ModIcon(space: widget.space.id, mod: m),
                trailing: MsText(f.size(m.size), role: MsTextRole.mono, tone: MsTextTone.secondary),
                // on a phone the detail opens in place of the list
                selected: phone ? null : sel?.file == m.file,
                onPressed: () {
                  setState(() => _closed = false);
                  openDetail(HubRoutes.mod(widget.space.id, m.file), over: false);
                },
              );
            },
            builder: (context, rows, {required all}) =>
                MsList(semanticLabel: v.modsListLabel, children: rows),
          );
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(
          v.installed,
          trailing: MsText(
            '${s.world.mods(mods.length)}, ${f.size(list.bytes)}',
            tone: MsTextTone.secondary,
          ),
        ),
        ListDetail(
          flex: const (3, 2),
          back: v.installed,
          open: opened != null,
          onBack: () => closeDetail(address),
          list: MsStack(
            gap: 12,
            children: [
              MsSplitRow(
                gap: 8,
                runGap: 8,
                start: MsTextInput(
                  controller: _query,
                  icon: MsIcons.search,
                  placeholder: v.searchMods,
                  semanticLabel: v.searchModsLabel,
                ),
                end: MsSelect<ModSort>(
                  semanticLabel: v.sortMods,
                  width: phone ? null : 216,
                  value: _sort,
                  options: [
                    for (final k in ModSort.values)
                      MsSelectOption(
                        value: k,
                        label: switch (k) {
                          ModSort.name => v.sortName,
                          ModSort.size => v.sortSize,
                          ModSort.recent => v.sortRecent,
                        },
                      ),
                  ],
                  onChanged: (k) => setState(() => _sort = k),
                ),
              ),
              MsSegmented<ModFilter>(
                semanticLabel: v.filterMods,
                value: filter,
                segments: [
                  for (final (k, n) in filters)
                    MsSegment(
                      value: k,
                      count: '$n',
                      label: switch (k) {
                        ModFilter.all => v.filterAll,
                        ModFilter.server => s.world.serverOnly,
                        ModFilter.client => s.world.playersOnly,
                        ModFilter.disabled => v.filterDisabled,
                        ModFilter.bare => v.filterBare,
                        ModFilter.changed => v.filterChanged(f.gen(list.n)),
                      },
                    ),
                ],
                onChanged: (k) => setState(() => _filter = k),
              ),
              rows,
              if (shown.length != mods.length)
                MsText(v.shownOf(shown.length, mods.length), tone: MsTextTone.secondary),
              MsText(v.modsReadOnly, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
            ],
          ),
          detail: sel == null
              ? null
              : ModDetail(
                  key: ValueKey(sel.file),
                  space: widget.space.id,
                  mod: sel,
                  onClose: phone
                      ? null
                      : () {
                          setState(() => _closed = true);
                          closeDetail(address);
                        },
                ),
        ),
      ],
    );
  }
}
