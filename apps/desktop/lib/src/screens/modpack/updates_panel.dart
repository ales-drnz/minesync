// Updates of the installed mods.

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import '../pack_browser/pack_icon.dart';
import 'mod_dialogs.dart';
import 'mod_labels.dart';

/// Updates shown before «Show all (…)»: the panel must not push the mod list
/// down.
const _updatesShort = 3;

class UpdatesPanel extends StatefulWidget {
  const UpdatesPanel({super.key, required this.mp});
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
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(
          s.updates,
          trailing: MsWrap(
            end: true,
            children: [
              if (at != null)
                MsText(
                  s.checkedAgo(context.s.fmt.ago(at, app.now())),
                  role: MsTextRole.bodyS,
                  tone: MsTextTone.secondary,
                ),
              if (available.isNotEmpty)
                MsButton(
                  label: s.updateAll(available.length),
                  size: MsButtonSize.small,
                  onPressed: mp.updateAll,
                )
              // during the check only the panel body says so
              else if (!mp.updatesLoading)
                MsButton(
                  label: s.checkUpdates,
                  size: MsButtonSize.small,
                  icon: MsIcons.refresh,
                  onPressed: mp.modrinthDown ? null : mp.checkUpdates,
                ),
            ],
          ),
        ),
        list.isEmpty
            ? mp.updatesLoading
                  ? LoadingNote(s.checking)
                  : MsText(
                      at == null ? s.notChecked : s.noUpdates,
                      role: MsTextRole.bodyS,
                      tone: MsTextTone.secondary,
                    )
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
                          meta: [
                            s.fromTo(modVersion(u.mod), u.latest?.versionNumber ?? '?'),
                            if (u.status == UpdateStatus.blocked && u.blockers.isNotEmpty)
                              blockerText(s, u.blockers.first, _name),
                          ],
                          leading: PackIcon(
                            url: mp.iconUrlOf(u.mod.projectId),
                            seed: u.mod.projectId ?? u.mod.key,
                            size: 32,
                          ),
                          trailing: u.status == UpdateStatus.blocked
                              ? MsButton(
                                  label: s.why,
                                  size: MsButtonSize.small,
                                  variant: MsButtonVariant.text,
                                  onPressed: () async {
                                    final c = await showBlockedUpdateDialog(
                                      context,
                                      u,
                                      name: _name,
                                    );
                                    if (c == BlockedUpdateChoice.hide) {
                                      mp.setPinned(u.mod.key, true);
                                    }
                                  },
                                )
                              : mp.updateQueued(u.mod.key)
                              ? MsChip(s.inChanges, tone: MsChipTone.good)
                              : MsButton(
                                  label: s.update,
                                  size: MsButtonSize.small,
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
                        size: MsButtonSize.small,
                        variant: MsButtonVariant.text,
                        onPressed: () => setState(() => _all = !_all),
                      ),
                    ),
                ],
              ),
      ],
    );
  }
}
