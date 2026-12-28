// Mods to add: the Modrinth search and the file from this PC.
import 'dart:async';
import 'dart:io' show File, FileSystemException;

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import '../errors.dart';
import 'mod_dialogs.dart';
import 'mod_labels.dart';

/// «From file…»: file path (like the server folder in the settings),
/// side defaulting to server only.
Future<void> showAddJarDialog(BuildContext context, ModpackController mp) => showMsDialog<void>(
  context: context,
  builder: (_) => _AddJarDialog(mp: mp),
);

class _AddJarDialog extends StatefulWidget {
  const _AddJarDialog({required this.mp});
  final ModpackController mp;

  @override
  State<_AddJarDialog> createState() => _AddJarDialogState();
}

class _AddJarDialogState extends State<_AddJarDialog> {
  final _path = TextEditingController();
  var _side = PackSide.server;
  String? _error;
  var _busy = false;

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final path = _path.text.trim();
    if (path.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.mp.addJar(path, side: _side);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (!mounted) return;
      final s = context.s.modpack;
      setState(() {
        _busy = false;
        _error = switch (e) {
          FileSystemException() => File(path).existsSync() ? s.jarUnreadable : s.jarMissing,
          _ => errorText(context.s, e),
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    return MsDialog(
      title: s.addJarTitle,
      icon: MsIcons.plus,
      onDismiss: () => Navigator.of(context).pop(),
      body: MsStack(
        gap: 12,
        children: [
          MsTextInput(
            label: s.jarPath,
            error: _error,
            controller: _path,
            mono: true,
            autofocus: true,
          ),
          MsFieldNotes(
            label: s.whereLabel,
            help: s.whereHint,
            child: MsSegmented<PackSide>(
              semanticLabel: s.whereLabel,
              value: _side,
              expand: true,
              segments: sideSegments(s),
              onChanged: (v) => setState(() => _side = v),
            ),
          ),
        ],
      ),
      actions: [
        MsButton(label: context.s.actions.cancel, onPressed: () => Navigator.of(context).pop()),
        MsButton(
          label: s.addButton(1),
          variant: MsButtonVariant.primary,
          loading: _busy,
          onPressed: _add,
        ),
      ],
    );
  }
}

class SearchPanel extends StatefulWidget {
  const SearchPanel({super.key, required this.mp, required this.space});
  final ModpackController mp;
  final SpaceSummary space;

  @override
  State<SearchPanel> createState() => _SearchPanelState();
}

class _SearchPanelState extends State<SearchPanel> {
  late final _q = TextEditingController(text: widget.mp.query);
  Timer? _debounce;
  String? _busy;

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => unawaited(widget.mp.search(v)));
  }

  Future<void> _install(SearchHitView h) async {
    final mp = widget.mp;
    final d = mp.draft!;
    setState(() => _busy = h.hit.projectId);
    try {
      final plan = await mp.planAddition(h.hit.projectId);
      if (!mounted) return;
      setState(() => _busy = null);
      if (plan.ok && plan.dependencies.isEmpty && plan.satisfied.isEmpty) {
        mp.add(plan);
        return;
      }
      final ok = await showAddDialog(
        context,
        plan,
        name: h.hit.title,
        loader: d.loader,
        mcVersion: d.mcVersion,
      );
      if (ok) mp.add(plan);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = null);
      toast(context, context.s.modpack.searchDown, detail: '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final mp = widget.mp;
    final d = mp.draft!;
    final ln = loaderLabel(context, d.loader);
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(
          s.searchTitle,
          trailing: MsButton(
            label: s.addJar,
            size: MsButtonSize.small,
            icon: MsIcons.plus,
            onPressed: () => showAddJarDialog(context, mp),
          ),
        ),
        // the only place mods are added from: Modrinth, or a separately
        // downloaded file
        MsStack(
          gap: 12,
          children: [
            MsTextInput(
              controller: _q,
              placeholder: s.searchPlaceholder,
              icon: MsIcons.search,
              semanticLabel: s.searchLabel,
              onChanged: _changed,
              onSubmitted: (v) => unawaited(mp.search(v)),
            ),
            MsSelect<MrSearchIndex>(
              semanticLabel: s.sortLabel,
              value: mp.sort,
              options: [
                MsSelectOption(value: MrSearchIndex.relevance, label: s.sortRelevance),
                MsSelectOption(value: MrSearchIndex.downloads, label: s.sortDownloads),
                MsSelectOption(value: MrSearchIndex.updated, label: s.sortUpdated),
              ],
              onChanged: (v) => mp.sort = v,
            ),
            MsSettingRow(
              title: s.onlyCompatible(widget.space.name),
              description: s.onlyCompatibleHint([ln, ?d.loaderVersion].join(' '), d.mcVersion),
              control: MsSwitch(
                value: mp.onlyCompatible,
                semanticLabel: s.onlyCompatible(widget.space.name),
                onChanged: (v) => mp.onlyCompatible = v,
              ),
            ),
            if (mp.modrinthDown && mp.results.isEmpty)
              // the notice above has the button to try again
              MsText(s.searchDownText, tone: MsTextTone.secondary)
            else if (mp.searching && mp.results.isEmpty)
              LoadingNote(context.s.actions.loading)
            else if (mp.query.isEmpty)
              MsText(s.searchEmpty, role: MsTextRole.bodyS, tone: MsTextTone.secondary)
            else if (mp.results.isEmpty)
              MsText(s.searchNone, role: MsTextRole.bodyS, tone: MsTextTone.secondary)
            else
              MsList(
                children: [
                  for (final h in mp.results)
                    MsListRow(
                      title: h.hit.title,
                      meta: [
                        s.hitMeta(
                          h.hit.author,
                          context.s.packBrowser.downloads(h.hit.downloads),
                          h.hit.description,
                        ),
                      ],
                      trailing: h.installed
                          ? MsStateMark(
                              icon: MsIcons.check,
                              label: s.chipInstalled,
                              tone: MsTone.free,
                            )
                          : !h.fits
                          ? MsText(
                              role: MsTextRole.bodyS,
                              tone: MsTextTone.secondary,
                              h.loaders.isNotEmpty &&
                                      !h.loaders.any(compatibleLoaders(d.loader).contains)
                                  ? s.notFor(ln)
                                  : s.notFor(d.mcVersion),
                            )
                          : MsButton(
                              label: _busy == h.hit.projectId ? s.installing : s.install,
                              size: MsButtonSize.small,
                              loading: _busy == h.hit.projectId,
                              onPressed: _busy != null ? null : () => _install(h),
                            ),
                    ),
                ],
              ),
            if (!mp.onlyCompatible)
              MsText(s.searchHint, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
          ],
        ),
      ],
    );
  }
}
