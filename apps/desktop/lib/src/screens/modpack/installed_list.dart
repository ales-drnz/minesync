// The installed mods, with filters and search.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show ModRow;

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../lazy_rows.dart';
import '../pack_browser/pack_icon.dart';
import 'mod_detail.dart';
import 'mod_labels.dart';

/// List filters: all, the two side exceptions (server only, players only)
/// and the disabled ones.
enum ModFilter {
  all,
  server,
  client,
  disabled;

  bool matches(PackMod m) => switch (this) {
    all => true,
    server => m.side == PackSide.server,
    client => m.side == PackSide.client,
    disabled => m.disabled,
  };

  String label(ModpackStrings s) => switch (this) {
    all => s.filterAll,
    server => s.filterServer,
    client => s.filterClient,
    disabled => s.filterDisabled,
  };
}

class InstalledPanel extends StatefulWidget {
  const InstalledPanel({super.key, required this.mp, required this.onOpen, this.open});
  final ModpackController mp;

  /// Shows the detail of the mod with this key.
  final ValueChanged<String> onOpen;

  /// The mod whose detail is beside the list, if any.
  final String? open;

  @override
  State<InstalledPanel> createState() => _InstalledPanelState();
}

class _InstalledPanelState extends State<InstalledPanel> {
  final _q = TextEditingController();
  var _filter = ModFilter.all;

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
    // icons are read after the first frame, never during build
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.mp.loadIcons());
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final mp = widget.mp;
    final d = mp.draft!;
    final removed = mp.changes?.removed ?? const <PackMod>[];
    final q = _q.text.trim().toLowerCase();
    final mods = [
      for (final m in d.mods)
        if (_filter.matches(m) &&
            (q.isEmpty || modName(m).toLowerCase().contains(q) || m.file.toLowerCase().contains(q)))
          m,
    ]..sort((a, b) => modName(a).toLowerCase().compareTo(modName(b).toLowerCase()));
    // read once for the whole list, not for every row
    final available = {
      for (final u in mp.pendingUpdates)
        if (u.status == UpdateStatus.available) u.mod.key: u,
    };
    final size = d.mods.fold(0, (a, m) => a + m.size);
    final requiredBy = <String, int>{};
    for (final m in d.mods) {
      for (final r in m.requires) {
        requiredBy[r] = (requiredBy[r] ?? 0) + 1;
      }
    }
    // first time: warn only if some mod was not found on Modrinth
    final manualKept =
        mp.packIsNew && (mp.base?.mods.any((m) => m.source == PackSource.manual) ?? false);
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(
          s.installed,
          trailing: MsText(
            [s.installedCount(d.mods.length), context.s.fmt.size(size)].join(', '),
            role: MsTextRole.bodyS,
            tone: MsTextTone.secondary,
          ),
        ),
        MsStack(
          gap: 12,
          children: [
            MsStack(
              gap: 8,
              children: [
                MsTextInput(controller: _q, placeholder: s.findInstalled, icon: MsIcons.search),
                MsSegmented<ModFilter>(
                  semanticLabel: s.filterLabel,
                  value: _filter,
                  expand: true,
                  segments: [
                    for (final f in ModFilter.values)
                      MsSegment(
                        value: f,
                        label: f.label(s),
                        count: '${d.mods.where(f.matches).length}',
                      ),
                  ],
                  onChanged: (f) => setState(() => _filter = f),
                ),
              ],
            ),
            if (manualKept)
              MsText(s.manualKept, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
            if (mods.isEmpty && removed.isEmpty)
              MsText(d.mods.isEmpty ? s.noMods : s.noMatch, tone: MsTextTone.secondary)
            else
              LazyRows(
                count: mods.length + removed.length,
                row: (context, i) => i < mods.length
                    ? _row(
                        context,
                        mods[i],
                        available[mods[i].key],
                        requiredBy[mods[i].projectId] ?? 0,
                      )
                    : ModRow(
                        name: modName(removed[i - mods.length]),
                        notes: [s.noteRemoved, s.inChanges],
                        leading: _icon(removed[i - mods.length]),
                      ),
                builder: (context, rows, {required all}) => MsList(children: rows),
              ),
            MsText(s.installedFoot, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
          ],
        ),
      ],
    );
  }

  Widget _icon(PackMod m) =>
      PackIcon(url: widget.mp.iconUrlOf(m.projectId), seed: m.projectId ?? m.key, size: 32);

  /// [update] is the available one, [requiredBy] how many mods need this one.
  Widget _row(BuildContext context, PackMod mod, UpdateCheck? update, int requiredBy) {
    final s = context.s.modpack;
    final mp = widget.mp;
    final before = mp.before(mod.key);
    final updated = before != null && before.versionId != mod.versionId;
    final toggled = before != null && before.disabled != mod.disabled;
    return ModRow(
      name: modName(mod),
      version: mod.versionNumber,
      side: mod.side.name,
      enabled: !mod.disabled,
      notes: [
        if (before == null && !mp.packIsNew) s.chipNew,
        if (mod.source == PackSource.manual) s.chipManual,
        if (updated)
          s.updatedFrom(modVersion(before))
        else if (update != null)
          s.available(update.latest?.versionNumber ?? ''),
        if (updated || toggled) s.inChanges,
        if (requiredBy > 0 && mod.auto) s.requiredBy(requiredBy),
      ],
      leading: _icon(mod),
      selected: widget.open == null ? null : widget.open == mod.key,
      onPressed: () => widget.onOpen(mod.key),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: PixelScope.of(context).d(8),
        children: [
          MsButton.icon(
            icon: MsIcons.trash,
            label: '${s.removeLabel}: ${modName(mod)}',
            variant: MsButtonVariant.text,
            onPressed: mp.locked ? null : () => removeMod(context, mp, mod.key),
          ),
          MsSwitch(
            value: !mod.disabled,
            semanticLabel: '${s.toggleLabel}: ${modName(mod)}',
            onChanged: mp.locked ? null : (_) => mp.toggle(mod.key),
          ),
        ],
      ),
    );
  }
}
