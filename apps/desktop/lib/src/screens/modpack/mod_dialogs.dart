// Dialogs of the Mods tab: dependencies of a mod to install, update or mod
// that cannot be installed (with the reason), loader change, CurseForge mods to
// download by hand and removal with dependents. Same rules as the other
// dialogs: what happens, what is safe, what to do.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/io.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import 'mod_labels.dart';

/// «Install …?»: the chosen mod, the dependencies to add and those that
/// are already there. True if the user confirms.
Future<bool> showAddDialog(
  BuildContext context,
  AddPlan plan, {
  required String name,
  required Loader loader,
  required String mcVersion,
}) async =>
    await showMsDialog<bool>(
      context: context,
      builder: (_) => AddDialog(plan: plan, name: name, loader: loader, mcVersion: mcVersion),
    ) ??
    false;

class AddDialog extends StatelessWidget {
  const AddDialog({
    super.key,
    required this.plan,
    required this.name,
    required this.loader,
    required this.mcVersion,
  });

  final AddPlan plan;
  final String name;
  final Loader loader;
  final String mcVersion;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final mod = plan.mod;
    if (!plan.ok || mod == null) {
      return MsDialog(
        title: s.addBlockedTitle(name),
        icon: MsIcons.warn,
        tone: MsDialogTone.warn,
        onDismiss: () => Navigator.of(context).pop(false),
        body: MsStack(
          gap: 12,
          children: [
            MsText(s.addBlockedText),
            MsList(
              children: [
                for (final b in plan.blockers)
                  MsListRow(title: name, meta: [blockerText(s, b, (id) => id)]),
              ],
            ),
          ],
        ),
        actions: [
          MsButton(
            label: context.s.actions.close,
            variant: MsButtonVariant.primary,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      );
    }
    final ln = loaderLabel(context, loader);
    final n = 1 + plan.dependencies.length;
    return MsDialog(
      title: s.addTitle(name),
      icon: MsIcons.mods,
      onDismiss: () => Navigator.of(context).pop(false),
      body: MsStack(
        gap: 12,
        children: [
          MsText(s.addText(name, plan.dependencies.length, ln, mcVersion)),
          MsList(
            children: [
              MsListRow(
                title: '${modName(mod)} ${modVersion(mod)}',
                meta: [s.chosen, ?context.s.world.side(mod.side.name)],
              ),
              for (final d in plan.dependencies)
                MsListRow(
                  title: '${modName(d)} ${modVersion(d)}',
                  meta: [s.requiredFor(name)],
                  trailing: MsText(s.willAdd, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
                ),
              for (final d in plan.satisfied)
                MsListRow(title: modName(d), meta: [s.alreadyThere(modVersion(d))]),
            ],
          ),
          MsText(s.addFoot, tone: MsTextTone.secondary, role: MsTextRole.bodyS),
        ],
      ),
      actions: [
        MsButton(
          label: context.s.actions.cancel,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        MsButton(
          label: s.addButton(n),
          variant: MsButtonVariant.primary,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

/// Outcome of the blocked-update dialog.
enum BlockedUpdateChoice { stay, hide }

Future<BlockedUpdateChoice> showBlockedUpdateDialog(
  BuildContext context,
  UpdateCheck u, {
  String Function(String id)? name,
}) async =>
    await showMsDialog<BlockedUpdateChoice>(
      context: context,
      builder: (_) => BlockedUpdateDialog(check: u, name: name ?? (id) => id),
    ) ??
    BlockedUpdateChoice.stay;

class BlockedUpdateDialog extends StatelessWidget {
  const BlockedUpdateDialog({super.key, required this.check, required this.name});

  final UpdateCheck check;
  final String Function(String id) name;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final m = check.mod;
    final v = check.latest?.versionNumber ?? '?';
    final versions = {for (final b in check.blockers) ...b.gameVersions}.toList();
    return MsDialog(
      title: s.updateBlockedTitle(modName(m), v),
      icon: MsIcons.warn,
      tone: MsDialogTone.warn,
      onDismiss: () => Navigator.of(context).pop(BlockedUpdateChoice.stay),
      body: MsStack(
        gap: 12,
        children: [
          MsFacts([
            MsFact(s.haveNow, '${modName(m)} ${modVersion(m)}'),
            for (final b in check.blockers) MsFact(s.why, blockerText(s, b, name)),
            if (versions.isNotEmpty) MsFact(s.toGetIt, 'Minecraft ${versions.join(', ')}'),
          ]),
          MsText(s.updateBlockedFoot, tone: MsTextTone.secondary, role: MsTextRole.bodyS),
        ],
      ),
      leadingActions: [
        MsButton(
          label: s.hideUpdate,
          variant: MsButtonVariant.text,
          onPressed: () => Navigator.of(context).pop(BlockedUpdateChoice.hide),
        ),
      ],
      actions: [
        MsButton(
          label: s.stayOn(modVersion(m)),
          variant: MsButtonVariant.primary,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(BlockedUpdateChoice.stay),
        ),
      ],
    );
  }
}

/// «Move … to …?»: how many stay, how many go away, how to go
/// back. True if the user confirms.
Future<bool> showLoaderChangeDialog(
  BuildContext context,
  CompatReport report, {
  required String server,
  required int head,
}) async =>
    await showMsDialog<bool>(
      context: context,
      builder: (_) => LoaderChangeDialog(report: report, server: server, head: head),
    ) ??
    false;

class LoaderChangeDialog extends StatelessWidget {
  const LoaderChangeDialog({
    super.key,
    required this.report,
    required this.server,
    required this.head,
  });

  final CompatReport report;
  final String server;
  final int head;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    // what changes: the loader, or only the version of Minecraft
    final loader = loaderLabel(context, report.target.loader);
    final version = report.target.loader == report.from.loader;
    final minecraft = context.s.world.minecraft;
    final to = version ? minecraft(report.target.mcVersion) : loader;
    final from = version
        ? minecraft(report.from.mcVersion)
        : loaderLabel(context, report.from.loader);
    final gone = report.blocked.map((e) => modName(e.mod)).toList();
    final names = gone.take(3).join(', ');
    return MsDialog(
      title: s.loaderTitle(server, to),
      icon: MsIcons.warn,
      tone: MsDialogTone.danger,
      step: version ? s.versionEyebrow : s.loaderEyebrow,
      onDismiss: () => Navigator.of(context).pop(false),
      body: MsStack(
        gap: 12,
        children: [
          MsText((version ? s.versionText : s.loaderText)(loader, report.target.mcVersion)),
          MsFacts([
            MsFact(s.keepTerm, s.keep(report.ready.length, to)),
            if (gone.isNotEmpty) MsFact(s.removedTerm, s.removed(gone.length, names)),
            if (gone.isNotEmpty) MsFact(s.worldTerm, s.worldLoss),
            MsFact(s.backTerm, s.backValue(head, from)),
          ]),
          MsText(s.loaderFoot, tone: MsTextTone.secondary, role: MsTextRole.bodyS),
        ],
      ),
      actions: [
        MsButton(
          label: s.stayOnLoader(from),
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        MsButton(
          label: s.switchTo(to),
          variant: MsButtonVariant.danger,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

/// «… must be downloaded by hand»: link to the page and path of the
/// downloaded file, verified with the pack's fingerprint and put in its
/// place in [root]. True if the file was put there.
Future<bool> showCurseForgeDialog(
  BuildContext context,
  PackMod mod, {
  required String root,
  required Loader loader,
  required String mcVersion,
}) async =>
    await showMsDialog<bool>(
      context: context,
      builder: (_) => CurseForgeDialog(mod: mod, root: root, loader: loader, mcVersion: mcVersion),
    ) ??
    false;

class CurseForgeDialog extends StatefulWidget {
  const CurseForgeDialog({
    super.key,
    required this.mod,
    required this.root,
    required this.loader,
    required this.mcVersion,
  });

  final PackMod mod;
  final String root;
  final Loader loader;
  final String mcVersion;

  @override
  State<CurseForgeDialog> createState() => _CurseForgeDialogState();
}

class _CurseForgeDialogState extends State<CurseForgeDialog> {
  final _path = TextEditingController();
  String? _error;
  var _busy = false;

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _use() async {
    final path = _path.text.trim();
    if (path.isEmpty) return;
    setState(() => _busy = true);
    try {
      final f = await hashFile(path, relPath: widget.mod.location);
      if (f.sha1 != widget.mod.sha1) throw const FormatException();
      final dest = insideRoot(widget.root, widget.mod.diskLocation);
      await Directory(File(dest).parent.path).create(recursive: true);
      await File(path).copy(dest);
      if (mounted) Navigator.of(context).pop(true);
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = context.s.modpack.cfWrong;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final app = AppStateScope.of(context);
    final page = widget.mod.curseforge?.pageUrl;
    return MsDialog(
      title: s.cfTitle(modName(widget.mod)),
      icon: MsIcons.download,
      onDismiss: () => Navigator.of(context).pop(false),
      body: MsStack(
        gap: 12,
        children: [
          MsText(s.cfText),
          MsText('1. ${s.cfStep1(loaderLabel(context, widget.loader), widget.mcVersion)}'),
          if (page != null)
            MsWrap(
              children: [
                MsButton(
                  label: s.cfOpen,
                  icon: MsIcons.globe,
                  onPressed: () => unawaited(app.modpackEnv.tools.openUrl(page)),
                ),
              ],
            ),
          MsText('2. ${s.cfStep2}'),
          MsTextInput(label: s.cfPath, error: _error, controller: _path, mono: true),
          MsText(s.cfFoot, tone: MsTextTone.secondary, role: MsTextRole.bodyS),
        ],
      ),
      actions: [
        MsButton(
          label: context.s.actions.cancel,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        MsButton(
          label: s.cfHaveFile,
          variant: MsButtonVariant.primary,
          loading: _busy,
          onPressed: _busy ? null : _use,
        ),
      ],
    );
  }
}

Future<bool> showRemoveDialog(BuildContext context, RemovePlan plan) async =>
    await showMsDialog<bool>(
      context: context,
      builder: (_) => RemoveDialog(plan: plan),
    ) ??
    false;

class RemoveDialog extends StatelessWidget {
  const RemoveDialog({super.key, required this.plan});
  final RemovePlan plan;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final name = modName(plan.target);
    final others = plan.dependents.length + plan.orphans.length;
    return MsDialog(
      title: s.removeTitle(name),
      icon: MsIcons.trash,
      tone: MsDialogTone.danger,
      onDismiss: () => Navigator.of(context).pop(false),
      body: MsStack(
        gap: 12,
        children: [
          MsText(s.removeText),
          if (plan.dependents.isNotEmpty || plan.orphans.isNotEmpty)
            MsFacts([
              if (plan.dependents.isNotEmpty)
                MsFact(s.dependentsTerm, s.usedBy(plan.dependents.length)),
              if (plan.orphans.isNotEmpty) MsFact(s.orphansTerm, s.orphans(plan.orphans.length)),
            ]),
          if (others > 0)
            MsList(
              children: [
                for (final m in [...plan.dependents, ...plan.orphans])
                  MsListRow(
                    title: modName(m),
                    meta: [s.dependsOn(name)],
                    trailing: MsText(
                      s.alsoRemoved,
                      role: MsTextRole.bodyS,
                      tone: MsTextTone.secondary,
                    ),
                  ),
              ],
            ),
        ],
      ),
      actions: [
        MsButton(
          label: context.s.actions.cancel,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        MsButton(
          label: s.removeButton(name, others),
          variant: MsButtonVariant.danger,
          icon: MsIcons.trash,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}
