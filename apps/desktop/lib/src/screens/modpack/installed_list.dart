// The installed mods, with filters and search.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../lazy_rows.dart';
import '../pack_browser/pack_icon.dart';
import 'mod_detail.dart';
import 'mod_labels.dart';

/// List filters: all, the two side exceptions (server only, players only)
/// and the disabled ones. The side also stays in the rows' signal.
enum ModFilter { all, server, client, disabled }

class InstalledPanel extends StatefulWidget {
  const InstalledPanel({required this.mp});
  final ModpackController mp;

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

  static bool _keep(ModFilter f, PackMod m) => switch (f) {
    ModFilter.all => true,
    ModFilter.server => m.side == PackSide.server,
    ModFilter.client => m.side == PackSide.client,
    ModFilter.disabled => m.disabled,
  };

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final mp = widget.mp;
    final d = mp.draft!;
    final removed = mp.changes?.removed ?? const <PackMod>[];
    final q = _q.text.trim().toLowerCase();
    final mods = [
      for (final m in d.mods)
        if (_keep(_filter, m) &&
            (q.isEmpty || modName(m).toLowerCase().contains(q) || m.file.toLowerCase().contains(q)))
          m,
    ]..sort((a, b) => modName(a).toLowerCase().compareTo(modName(b).toLowerCase()));
    int count(ModFilter f) => d.mods.where((m) => _keep(f, m)).length;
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
    final locked = mp.locked;
    // first time: warn only if some mod was not found on Modrinth
    final manualKept =
        mp.packIsNew && (mp.base?.mods.any((m) => m.source == PackSource.manual) ?? false);
    return MsStack(
      gap: 8,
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
            MsTextInput(
              controller: _q,
              placeholder: s.findInstalled,
              semanticLabel: s.findInstalled,
            ),
            MsSegmented<ModFilter>(
              semanticLabel: s.filterLabel,
              value: _filter,
              segments: [
                MsSegment(
                  value: ModFilter.all,
                  label: s.filterAll,
                  count: '${count(ModFilter.all)}',
                ),
                MsSegment(
                  value: ModFilter.server,
                  label: s.filterServer,
                  count: '${count(ModFilter.server)}',
                  icon: MsIcons.server,
                ),
                MsSegment(
                  value: ModFilter.client,
                  label: s.filterClient,
                  count: '${count(ModFilter.client)}',
                  icon: MsIcons.user,
                ),
                MsSegment(
                  value: ModFilter.disabled,
                  label: s.filterDisabled,
                  count: '${count(ModFilter.disabled)}',
                ),
              ],
              onChanged: (f) => setState(() => _filter = f),
            ),
            if (manualKept)
              MsText(s.manualKept, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
            if (mods.isEmpty && removed.isEmpty)
              MsText(
                d.mods.isEmpty ? s.noMods : s.noMatch,
                role: MsTextRole.bodyS,
                tone: MsTextTone.secondary,
              )
            else
              LazyRows(
                count: mods.length + removed.length,
                row: (context, i) {
                  if (i >= mods.length) {
                    final m = removed[i - mods.length];
                    return MsListRow(
                      title: modName(m),
                      meta: [s.lineRemoved(modName(m))],
                      trailing: MsChip(s.inChanges, tone: MsChipTone.good),
                    );
                  }
                  final m = mods[i];
                  return ModRow(
                    mod: m,
                    mp: mp,
                    update: available[m.key],
                    requiredBy: m.projectId == null ? 0 : (requiredBy[m.projectId!] ?? 0),
                    locked: locked,
                  );
                },
                builder: (context, rows, {required all}) => MsList(children: rows),
              ),
          ],
        ),
        MsWrap(
          end: true,
          children: [
            MsText(
              locked ? s.readOnlyHint : s.installedFoot,
              role: MsTextRole.bodyS,
              tone: MsTextTone.secondary,
            ),
          ],
        ),
      ],
    );
  }
}

class ModRow extends StatelessWidget {
  const ModRow({
    super.key,
    required this.mod,
    required this.mp,
    required this.update,
    required this.requiredBy,
    required this.locked,
  });

  final PackMod mod;
  final ModpackController mp;

  /// The available update of this mod, if any.
  final UpdateCheck? update;
  final int requiredBy;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final before = mp.before(mod.key);
    final isNew = before == null && !mp.packIsNew;
    final upd = update;
    final queuedUpdate = before != null && before.versionId != mod.versionId;
    final queuedToggle = before != null && before.disabled != mod.disabled;
    final status = <String>[
      if (isNew) s.chipNew,
      if (mod.source == PackSource.manual) s.chipManual,
      if (queuedUpdate) s.toUpdate(modVersion(mod)),
      if (upd != null && !queuedUpdate) s.available(upd.latest?.versionNumber ?? ''),
      if (mod.disabled) s.chipDisabled,
      if (queuedToggle || queuedUpdate) s.inChanges,
    ];
    // in the row only what is needed at a glance: version, file and
    // hash are in the detail (the row itself or the "i" button)
    // explanations are sentences: they go below the data, as text
    final note = mod.source == PackSource.manual
        ? s.manualNote
        : requiredBy > 0 && mod.auto
        ? s.requiredBy(requiredBy)
        : null;
    void open() => unawaited(showModDetailDialog(context, mp, mod.key));
    return MsListRow(
      leading: PackIcon(url: mp.iconUrlOf(mod.projectId), seed: mod.projectId ?? mod.key, size: 32),
      title: modName(mod),
      meta: [...status, ?note],
      onPressed: open,
      trailing: Row(
        spacing: PixelScope.of(context).d(8),
        children: [
          sideMarker(context, mod.side),
          MsButton.icon(
            icon: MsIcons.info,
            label: '${s.detail}: ${modName(mod)}',
            size: MsButtonSize.small,
            variant: MsButtonVariant.text,
            onPressed: open,
          ),
          MsSwitch(
            value: !mod.disabled,
            semanticLabel: '${s.toggleLabel}: ${modName(mod)}',
            onChanged: locked ? null : (_) => mp.toggle(mod.key),
          ),
          MsButton.icon(
            icon: MsIcons.trash,
            label: '${s.removeLabel}: ${modName(mod)}',
            size: MsButtonSize.small,
            variant: MsButtonVariant.text,
            onPressed: locked ? null : () => removeMod(context, mp, mod.key),
          ),
        ],
      ),
    );
  }
}
