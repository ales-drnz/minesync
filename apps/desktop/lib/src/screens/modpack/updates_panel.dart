// Updates of the installed mods.

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../pack_browser/pack_icon.dart';
import 'mod_dialogs.dart';
import 'mod_labels.dart';

/// Updates shown before «Show all (…)»: the panel must not push the mod list
/// down.
const _updatesShort = 3;

class UpdatesPanel extends StatefulWidget {
  const UpdatesPanel({required this.mp});
  final ModpackController mp;

  @override
  State<UpdatesPanel> createState() => _UpdatesPanelState();
}

class _UpdatesPanelState extends State<UpdatesPanel> {
  bool _all = false;

  ModpackController get mp => widget.mp;

  String _name(String projectId) => mp.draft?.byProject(projectId)?.name ?? projectId;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final app = AppStateScope.of(context);
    final all = mp.pendingUpdates;
    final list = _all ? all : all.take(_updatesShort).toList();
    final available = all.where(
      (u) => u.status == UpdateStatus.available && !mp.updateQueued(u.mod.key),
    );
    final at = mp.updatesAt;
    return MsPanel(
      title: s.updates,
      actions: [
        if (at != null)
          MsText.small(s.checkedAgo(context.s.fmt.ago(at, app.now())), tone: MsTextTone.secondary),
        if (available.isNotEmpty)
          MsButton(
            label: s.updateAll(available.length),
            size: MsButtonSize.sm,
            onPressed: mp.updateAll,
          )
        // during the check only the panel body says so
        else if (!mp.updatesLoading)
          MsButton(
            label: s.checkUpdates,
            size: MsButtonSize.sm,
            icon: const MsIcon(MsIcons.refresh),
            onPressed: mp.modrinthDown ? null : mp.checkUpdates,
          ),
      ],
      child: list.isEmpty
          ? mp.updatesLoading
                ? MsRow(
                    children: [
                      const MsSpinner(),
                      MsText.small(s.checking, tone: MsTextTone.secondary),
                    ],
                  )
                : MsText.small(at == null ? s.notChecked : s.noUpdates, tone: MsTextTone.secondary)
          : MsStack(
              gap: 8,
              children: [
                MsList(
                  children: [
                    for (final u in list)
                      MsListRow(
                        // the name, the versions below; for blocked ones
                        // also the reason
                        title: modName(u.mod),
                        // the versions as data, the reason (a sentence)
                        // below as text
                        metaChild: metaWithNote(
                          [s.fromTo(modVersion(u.mod), u.latest?.versionNumber ?? '?')],
                          u.status == UpdateStatus.blocked && u.blockers.isNotEmpty
                              ? blockerText(s, u.blockers.first, _name)
                              : null,
                        ),
                        lead: PackIcon(
                          url: mp.iconUrlOf(u.mod.projectId),
                          seed: u.mod.projectId ?? u.mod.key,
                          size: 32,
                        ),
                        trail: u.status == UpdateStatus.blocked
                            ? MsButton(
                                label: s.why,
                                size: MsButtonSize.sm,
                                variant: MsButtonVariant.ghost,
                                onPressed: () async {
                                  final c = await showBlockedUpdateDialog(context, u, name: _name);
                                  if (c == BlockedUpdateChoice.hide) mp.setPinned(u.mod.key, true);
                                },
                              )
                            : mp.updateQueued(u.mod.key)
                            ? MsChip(s.inChanges, tone: MsChipTone.accent)
                            : MsButton(
                                label: s.update,
                                size: MsButtonSize.sm,
                                onPressed: () => mp.update(u.mod.key),
                              ),
                      ),
                  ],
                ),
                if (all.length > _updatesShort)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: MsButton(
                      label: _all ? s.showFewer : s.showAll(all.length),
                      size: MsButtonSize.sm,
                      variant: MsButtonVariant.ghost,
                      onPressed: () => setState(() => _all = !_all),
                    ),
                  ),
              ],
            ),
    );
  }
}
