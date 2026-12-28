// Detail of an installed mod, beside the list or in a dialog, and its removal.
import 'dart:async';

import 'package:flutter/services.dart';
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

/// The detail of [mod] beside the list. It takes the focus; Esc closes it and
/// gives the focus back to the row.
class ModDetailPane extends StatefulWidget {
  const ModDetailPane({super.key, required this.mp, required this.mod, required this.onClose});
  final ModpackController mp;
  final PackMod mod;
  final VoidCallback onClose;

  @override
  State<ModDetailPane> createState() => _ModDetailPaneState();
}

class _ModDetailPaneState extends State<ModDetailPane> {
  final _closeButton = FocusNode(debugLabel: 'ModDetailPane close');
  final _before = FocusManager.instance.primaryFocus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _closeButton.requestFocus();
    });
  }

  @override
  void dispose() {
    _closeButton.dispose();
    super.dispose();
  }

  void _close() {
    if (_before?.context?.mounted ?? false) _before!.requestFocus();
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final mod = widget.mod;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: modName(mod),
        child: MsPane(
          padding: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.only(left: g.d(8)),
                child: Row(
                  spacing: g.d(8),
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: MsText(modName(mod), role: MsTextRole.titleM, fitWords: true),
                      ),
                    ),
                    MsButton.icon(
                      icon: MsIcons.x,
                      label: context.s.modpack.closeDetail,
                      variant: MsButtonVariant.text,
                      focusNode: _closeButton,
                      onPressed: _close,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(g.d(8)),
                  child: MsStack(
                    children: [
                      _Detail(mp: widget.mp, mod: mod),
                      MsWrap(
                        children: [
                          _removeButton(
                            context,
                            widget.mp,
                            () => unawaited(removeMod(context, widget.mp, mod.key)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The detail of a mod in a dialog, where there is no room beside the list.
/// It follows the changes live and closes itself if the mod leaves the list.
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
        return MsDialog(
          title: modName(mod),
          onDismiss: _close,
          body: _Detail(mp: mp, mod: mod),
          // on the left, away from «Close»: removing is the action not to get wrong
          leadingActions: [_removeButton(context, mp, _remove)],
          actions: [MsButton(label: context.s.actions.close, onPressed: _close)],
        );
      },
    );
  }
}

Widget _removeButton(BuildContext context, ModpackController mp, VoidCallback remove) => MsButton(
  label: context.s.modpack.remove,
  variant: MsButtonVariant.text,
  icon: MsIcons.trash,
  onPressed: mp.locked ? null : remove,
);

/// Identity, file, where it is needed and the choices about [mod].
class _Detail extends StatelessWidget {
  const _Detail({required this.mp, required this.mod});
  final ModpackController mp;
  final PackMod mod;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final manual = mod.source == PackSource.manual;
    final about = <String>[
      ?switch (mod.source) {
        PackSource.modrinth => 'Modrinth',
        PackSource.curseforge => 'CurseForge',
        PackSource.manual => null,
      },
      context.s.fmt.size(mod.size),
      if (manual) s.chipManual,
    ];
    return MsStack(
      children: [
        Row(
          spacing: PixelScope.of(context).d(12),
          children: [
            PackIcon(url: mp.iconUrlOf(mod.projectId), seed: mod.projectId ?? mod.key),
            Expanded(
              child: MsStack(
                gap: 0,
                children: [
                  if (mod.versionNumber != null) MsText(mod.versionNumber!, role: MsTextRole.label),
                  MsText(about.join(', '), role: MsTextRole.bodyS, tone: MsTextTone.secondary),
                ],
              ),
            ),
          ],
        ),
        if (manual) MsText(s.manualText, tone: MsTextTone.secondary),
        MsFacts([
          MsFact(s.file, mod.file, mono: true),
          MsFact('SHA-1', '${mod.sha1.substring(0, 4)}…${mod.sha1.substring(36)}', mono: true),
          MsFact(s.viewClient, switch (mod.side) {
            PackSide.both => s.inClientPack,
            PackSide.client => s.onlyClientPack,
            PackSide.server => s.notInClientPack,
          }),
          if (manual) MsFact(s.manualUpdate, s.manualUpdateValue),
        ]),
        if (mod.source == PackSource.modrinth && mod.projectId != null)
          MsWrap(
            children: [
              MsButton(
                label: s.openModrinth,
                icon: MsIcons.globe,
                onPressed: () => mp.openUrl('https://modrinth.com/project/${mod.projectId}'),
              ),
            ],
          ),
        MsFieldNotes(
          label: s.whereLabel,
          help: s.whereHint,
          child: MsSegmented<PackSide>(
            semanticLabel: s.whereLabel,
            value: mod.side,
            expand: true,
            segments: sideSegments(s),
            onChanged: mp.locked ? null : (v) => mp.setSide(mod.key, v),
          ),
        ),
        if (mod.side.onClient || mod.source == PackSource.modrinth)
          MsList(
            children: [
              if (mod.side.onClient)
                MsCheckbox(
                  value: mod.optional,
                  label: s.optionalForPlayers,
                  onChanged: (v) => mp.setOptional(mod.key, v),
                ),
              if (mod.source == PackSource.modrinth)
                MsCheckbox(
                  value: mod.pinned,
                  label: s.pinLabel,
                  onChanged: (v) => mp.setPinned(mod.key, v),
                ),
            ],
          ),
        MsText(s.detailNote, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
      ],
    );
  }
}
