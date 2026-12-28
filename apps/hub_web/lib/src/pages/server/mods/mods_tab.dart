// Mods tab: summary (how many, how much they weigh, loader, without metadata),
// list with the jar icon (or the default icon), search, sorting and filters,
// detail with version, loader, authors, description, site (http/https only,
// opened in a new tab), license; or "nessun metadato".
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../api/pack_file.dart';
import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/lazy_rows.dart';
import '../../../widgets/page.dart';
import '../widgets/load_state.dart';
import 'mod_detail.dart';
import 'pack_card.dart';

enum ModSort { name, size, recent }

enum ModFilter { all, meta, bare, changed }

class ModsTab extends StatefulWidget {
  const ModsTab({super.key, required this.space});
  final SpaceSummary space;

  @override
  State<ModsTab> createState() => _ModsTabState();
}

class _ModsTabState extends State<ModsTab> {
  late Future<ModList> _list;
  late Future<(ClientPack, PackFile?)> _pack;
  final _query = TextEditingController();
  var _sort = ModSort.name;
  var _filter = ModFilter.all;
  String? _selected;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _load();
    _query.addListener(() => setState(() {}));
  }

  void _load() {
    final api = HubStateScope.read(context).api;
    _list = api.mods(widget.space.id);
    _pack = () async {
      final p = await api.pack(widget.space.id);
      // the pack file is only needed for each mod's side
      final file = p.available
          ? await api.packFile(widget.space.id).catchError((Object _) => null)
          : null;
      return (p, file);
    }();
  }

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
  Widget build(BuildContext context) => FutureBuilder<(ClientPack, PackFile?)>(
    future: _pack,
    builder: (context, pack) => FutureBuilder<ModList>(
      future: _list,
      builder: (context, snap) {
        if (!snap.hasData) return LoadState(error: snap.error, onRetry: () => setState(_load));
        return MsStack(
          gap: 24,
          children: [
            if (pack.data case (final p, _)) PackCard(space: widget.space, pack: p),
            if (pack.hasError) MsText.small(context.s.pack.loadError, tone: MsTextTone.secondary),
            _body(context, snap.data!, pack.data?.$2),
          ],
        );
      },
    ),
  );

  bool _matches(ModInfo m, String q) =>
      q.isEmpty ||
      m.file.toLowerCase().contains(q) ||
      (m.name?.toLowerCase().contains(q) ?? false) ||
      m.authors.any((a) => a.toLowerCase().contains(q));

  Widget _body(BuildContext context, ModList list, PackFile? packFile) {
    final s = context.s;
    final v = s.server;
    final f = s.fmt;
    final mods = list.mods;
    if (mods.isEmpty) {
      return MsPanel(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: PixelScope.of(context).d(24)),
          child: MsEmptyState(
            title: v.noModsTitle,
            text: v.noModsText,
            art: const MsIcon(MsIcons.mods, size: 32),
          ),
        ),
      );
    }
    final byFile = packFile?.byFile ?? const <String, PackEntry>{};
    final bare = mods.where((m) => m.bare).length;
    final changed = mods.where((m) => m.changed).length;
    final q = _query.text.trim().toLowerCase();
    final shown =
        mods
            .where((m) => _matches(m, q))
            .where(
              (m) => switch (_filter) {
                ModFilter.all => true,
                ModFilter.meta => !m.bare,
                ModFilter.bare => m.bare,
                ModFilter.changed => m.changed,
              },
            )
            .toList()
          ..sort(
            (a, b) => switch (_sort) {
              ModSort.name => modTitle(a).toLowerCase().compareTo(modTitle(b).toLowerCase()),
              ModSort.size => b.size.compareTo(a.size),
              ModSort.recent => (b.since ?? 0).compareTo(a.since ?? 0),
            },
          );
    final sel = _closed
        ? null
        : mods.where((m) => m.file == _selected).firstOrNull ?? shown.firstOrNull;
    final lo = list.chip.loader;
    final summary = MsPanel(
      child: AutoGrid(
        minWidth: 180,
        children: [
          MsStat(value: '${mods.length}', label: v.modsLabel, icon: const MsIcon(MsIcons.mods)),
          MsStat(
            value: f.size(list.bytes),
            label: v.modsTotal,
            icon: const MsIcon(MsIcons.disk),
            iconTone: MsTextTone.info,
          ),
          MsStat(
            value: lo == null ? '—' : s.world.loader(lo.name),
            label: v.loaderLabel(list.chip.loaderVersion),
            icon: const MsIcon(MsIcons.gear),
          ),
          MsStat(
            value: '$bare',
            label: v.bareLabel,
            icon: const MsIcon(MsIcons.info),
            iconTone: bare > 0 ? MsTextTone.warn : MsTextTone.accent,
          ),
        ],
      ),
    );
    final listPart = MsStack(
      gap: 12,
      children: [
        MsRow(
          gap: 12,
          children: [
            SizedBox(
              width: PixelScope.of(context).d(280),
              child: MsTextInput(
                controller: _query,
                placeholder: v.searchMods,
                semanticLabel: v.searchModsLabel,
              ),
            ),
            SizedBox(
              width: PixelScope.of(context).d(200),
              child: MsSelect<ModSort>(
                semanticLabel: v.sortMods,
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
          ],
        ),
        MsScrollX(
          child: MsSegmented<ModFilter>(
            semanticLabel: v.filterMods,
            value: _filter,
            segments: [
              for (final (k, n) in [
                (ModFilter.all, mods.length),
                (ModFilter.meta, mods.length - bare),
                (ModFilter.bare, bare),
                if (changed > 0) (ModFilter.changed, changed),
              ])
                MsSegment(
                  value: k,
                  label: switch (k) {
                    ModFilter.all => v.filterAll(n),
                    ModFilter.meta => v.filterMeta(n),
                    ModFilter.bare => v.filterBare(n),
                    ModFilter.changed => v.filterChanged(s.fmt.gen(list.n), n),
                  },
                ),
            ],
            onChanged: (k) => setState(() => _filter = k),
          ),
        ),
        if (shown.isEmpty)
          MsText(v.noMatch, tone: MsTextTone.secondary)
        else
          LazyRows(
            count: shown.length,
            row: (context, i) {
              final m = shown[i];
              return MsListRow(
                lead: ModIcon(space: widget.space.id, mod: m, size: 28),
                title: modTitle(m),
                meta: m.bare ? listMeta([m.file, v.noMetaShort]) : listMeta([?m.version, m.file]),
                trail: MsRow(
                  gap: 8,
                  wrap: false,
                  children: [
                    // exceptions at a glance as in the app: side with an icon
                    // (the meaning in the tooltip), state in words
                    if (byFile[m.file.toLowerCase()] case final e?) ...[
                      if (e.disabled)
                        MsMeta([s.pack.disabled])
                      else if (e.optional)
                        MsMeta([s.pack.optional]),
                      if (!e.disabled && e.side == 'server')
                        MsIconTag(const MsIcon(MsIcons.server), tooltip: s.pack.sideServerTip)
                      else if (!e.disabled && e.side == 'client')
                        MsIconTag(const MsIcon(MsIcons.user), tooltip: s.pack.sideClientTip),
                    ],
                    MsText.mono(f.size(m.size), tone: MsTextTone.secondary),
                  ],
                ),
                selected: sel?.file == m.file,
                semanticLabel: modTitle(m),
                onTap: () => setState(() {
                  _selected = m.file;
                  _closed = false;
                }),
              );
            },
            builder: (context, rows, {required all}) =>
                MsList(semanticLabel: v.modsListLabel, children: rows),
          ),
        if (shown.length != mods.length)
          MsText.small(v.shownOf(shown.length, mods.length), tone: MsTextTone.secondary),
      ],
    );
    final detail = sel == null
        ? null
        : ModDetail(
            key: ValueKey(sel.file),
            space: widget.space.id,
            mod: sel,
            onClose: () => setState(() => _closed = true),
          );
    return MsStack(
      gap: 16,
      children: [
        summary,
        Columns(minWidth: 360, children: [(3, listPart), if (detail != null) (2, detail)]),
      ],
    );
  }
}
