// Detail of an installed mod and its removal.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../pack_browser/pack_icon.dart';
import 'mod_dialogs.dart';
import 'mod_labels.dart';

/// Removal with the dependents dialog.
Future<void> removeMod(BuildContext context, ModpackController mp, String key) async {
  final plan = mp.planRemoval(key);
  if (plan == null) return;
  if (await showRemoveDialog(context, plan)) mp.remove(plan);
}

/// Detail of a mod in a dialog of its own (from the row or the "i"
/// button): identity, file, where it is needed, switches and «Remove…».
/// Follows the changes live and closes itself if the mod leaves the list.
Future<void> showModDetailDialog(BuildContext context, ModpackController mp, String key) =>
    showMsDialog<void>(
      context: context,
      builder: (_) => _ModDetailDialog(host: context, mp: mp, modKey: key),
    );

class _ModDetailDialog extends StatefulWidget {
  const _ModDetailDialog({required this.host, required this.mp, required this.modKey});

  /// Context of the tab: «Remove…» opens its dialog from there, after
  /// closing this one (never two dialogs on top of each other).
  final BuildContext host;
  final ModpackController mp;
  final String modKey;

  @override
  State<_ModDetailDialog> createState() => _ModDetailDialogState();
}

class _ModDetailDialogState extends State<_ModDetailDialog> {
  var _closing = false;

  void _close() {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  void _remove() {
    _close();
    final host = widget.host;
    if (host.mounted) unawaited(removeMod(host, widget.mp, widget.modKey));
  }

  @override
  Widget build(BuildContext context) {
    final mp = widget.mp;
    return ListenableBuilder(
      listenable: mp,
      builder: (context, _) {
        final mod = mp.draft?.byKey(widget.modKey);
        if (mod == null) {
          // removed or changes undone: the detail no longer makes sense
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _close();
          });
          return const SizedBox.shrink();
        }
        return _dialog(context, mod);
      },
    );
  }

  Widget _dialog(BuildContext context, PackMod mod) {
    final s = context.s.modpack;
    final fmt = context.s.fmt;
    final mp = widget.mp;
    final manual = mod.source == PackSource.manual;
    final modrinth = mod.source == PackSource.modrinth;
    final locked = mp.locked;
    // source, size and the note for hand-added ones, as labels
    final line = <String>[
      ?switch (mod.source) {
        PackSource.modrinth => 'Modrinth',
        PackSource.curseforge => 'CurseForge',
        PackSource.manual => null,
      },
      fmt.size(mod.size),
      if (manual) s.manualAdded,
    ];
    return MsDialog(
      title: modName(mod),
      onDismiss: _close,
      body: MsStack(
        gap: 16,
        children: [
          MsRow(
            gap: 12,
            wrap: false,
            children: [
              PackIcon(url: mp.iconUrlOf(mod.projectId), seed: mod.projectId ?? mod.key, size: 48),
              Expanded(
                child: MsStack(
                  gap: 4,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (mod.versionNumber != null) MsText(mod.versionNumber!, weight: 700),
                    MsMeta(line),
                  ],
                ),
              ),
            ],
          ),
          if (manual) MsText.small(s.manualText, tone: MsTextTone.secondary),
          MsFacts([
            MsFact(s.file, mod.file),
            MsFact('SHA-1', '${mod.sha1.substring(0, 4)}…${mod.sha1.substring(36)}'),
            MsFact(s.viewClient, switch (mod.side) {
              PackSide.both => s.inClientPack,
              PackSide.client => s.onlyClientPack,
              PackSide.server => s.notInClientPack,
            }),
            if (manual) MsFact(s.manualUpdate, s.manualUpdateValue),
          ]),
          MsField(
            label: s.whereLabel,
            help: s.whereHint,
            child: MsScrollX(
              child: MsSegmented<PackSide>(
                semanticLabel: s.whereLabel,
                value: mod.side,
                segments: sideSegments(s),
                onChanged: locked ? null : (v) => mp.setSide(mod.key, v),
              ),
            ),
          ),
          if (mod.side.onClient)
            MsSwitch(
              value: mod.optional,
              label: s.optionalForPlayers,
              onChanged: (v) => mp.setOptional(mod.key, v),
            ),
          if (modrinth)
            MsSwitch(
              value: mod.pinned,
              label: s.pinLabel,
              onChanged: (v) => mp.setPinned(mod.key, v),
            ),
          if (modrinth && mod.projectId != null)
            Align(
              alignment: Alignment.centerLeft,
              child: MsButton(
                label: s.openModrinth,
                size: MsButtonSize.sm,
                variant: MsButtonVariant.ghost,
                icon: const MsIcon(MsIcons.globe),
                onPressed: () => mp.openUrl('https://modrinth.com/project/${mod.projectId}'),
              ),
            ),
          MsText.small(s.detailNote, tone: MsTextTone.secondary),
        ],
      ),
      // on the left, away from «Close»: removing is the action not to get wrong
      leadingActions: [
        MsButton(
          label: s.remove,
          variant: MsButtonVariant.ghost,
          // red only on the icon: the button stays discreet
          icon: MsIcon(MsIcons.trash, color: locked ? null : MsTheme.colorsOf(context).err),
          onPressed: locked ? null : _remove,
        ),
      ],
      actions: [
        MsButton(
          label: context.s.actions.close,
          variant: MsButtonVariant.primary,
          autofocus: true,
          onPressed: _close,
        ),
      ],
    );
  }
}
