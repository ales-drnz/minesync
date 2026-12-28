// Change of Minecraft version or loader, with the check of every mod.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_minecraft/ms_minecraft.dart' show pickJava, requiredJava;
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import '../lazy_rows.dart';
import 'mod_dialogs.dart';
import 'mod_labels.dart';

/// Asks for the new version or loader, checks the mods and puts the change in
/// the draft. A change that removes mods is confirmed in a dialog of its own;
/// refusing it goes back to the check.
Future<void> changeTarget(BuildContext context, ModpackController mp, SpaceSummary space) async {
  unawaited(mp.space.ensureJava());
  CompatReport? report;
  while (context.mounted) {
    final checked = report;
    report = await showMsDialog<CompatReport>(
      context: context,
      builder: (_) => RetargetDialog(mp: mp, head: space.headN, report: checked),
    );
    if (report == null || !context.mounted) return;
    if (report.target.loader == report.from.loader && report.blocked.isEmpty ||
        await showLoaderChangeDialog(context, report, server: space.name, head: space.headN)) {
      return mp.retarget(report);
    }
  }
}

/// Closes with the check of the change to make.
class RetargetDialog extends StatefulWidget {
  const RetargetDialog({super.key, required this.mp, required this.head, this.report});
  final ModpackController mp;
  final int head;

  /// Check already done.
  final CompatReport? report;

  /// Check to show on opening (tests).
  @visibleForTesting
  static CompatReport? debugReport;

  @override
  State<RetargetDialog> createState() => _RetargetDialogState();
}

class _RetargetDialogState extends State<RetargetDialog> {
  late CompatReport? _report = widget.report ?? RetargetDialog.debugReport;
  late String _mc = _report?.target.mcVersion ?? widget.mp.draft!.mcVersion;
  late Loader _loader = _report?.target.loader ?? widget.mp.draft!.loader;
  late String? _loaderVersion = _report == null
      ? widget.mp.draft!.loaderVersion
      : _report!.loaderVersion;
  late List<(String, bool)>? _loaderVersions = _loaderVersion == null || _report == null
      ? null
      : [(_loaderVersion!, true)];
  List<String>? _versions;
  var _releasesOnly = true;
  var _checking = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadVersions());
    if (_report == null) unawaited(_loadLoaderVersions());
  }

  Future<void> _loadVersions() async {
    try {
      final v = await widget.mp.minecraftVersions(releasesOnly: _releasesOnly);
      if (mounted) setState(() => _versions = v);
    } on Object {
      if (mounted) setState(() => _versions = const []);
    }
  }

  Future<void> _loadLoaderVersions() async {
    if (_loader == Loader.vanilla) {
      setState(() {
        _loaderVersions = const [];
        _loaderVersion = null;
      });
      return;
    }
    setState(() => _loaderVersions = null);
    final (loader, mc) = (_loader, _mc);
    var found = const <(String, bool)>[];
    try {
      found = await widget.mp.loaderVersions(loader, mc);
    } on Object {
      // none: the field says so
    }
    // another choice in the meantime has its own answer
    if (!mounted || loader != _loader || mc != _mc) return;
    final d = widget.mp.draft!;
    setState(() {
      _loaderVersions = found;
      _loaderVersion = d.loader == loader && d.mcVersion == mc
          ? d.loaderVersion
          : (found.where((e) => e.$2).firstOrNull ?? found.firstOrNull)?.$1;
    });
  }

  void _pick({String? mc, Loader? loader}) {
    setState(() {
      _mc = mc ?? _mc;
      _loader = loader ?? _loader;
      _report = null;
      _error = null;
    });
    unawaited(_loadLoaderVersions());
  }

  Future<void> _check() async {
    final (mc, loader, version) = (_mc, _loader, _loaderVersion);
    // the check of a choice changed in the meantime is of no use
    bool same() => mc == _mc && loader == _loader && version == _loaderVersion;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final r = await widget.mp.checkRetarget(mc, loader, version);
      if (mounted && same()) setState(() => _report = r);
    } on Object catch (e) {
      if (mounted && same()) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mp = widget.mp;
    return ListenableBuilder(
      listenable: Listenable.merge([mp, mp.space]),
      builder: (context, _) {
        final s = context.s.modpack;
        final r = _report;
        final d = mp.draft!;
        final changed =
            _mc != d.mcVersion || _loader != d.loader || _loaderVersion != d.loaderVersion;
        final ready = changed && (_loader == Loader.vanilla || _loaderVersion != null);
        return MsDialog(
          title: s.retargetTitle,
          icon: MsIcons.refresh,
          onDismiss: () => Navigator.of(context).pop(),
          body: MsStack(
            children: [
              if (r == null) MsText(s.retargetIntro),
              _choice(context, d),
              ?_java(context),
              if (_error != null)
                MsAlert(title: s.modrinthDown, text: s.retargetFailed, tone: MsTone.stale),
              if (_checking) LoadingNote(s.checkingMods),
              if (r != null) ..._result(context, r),
            ],
          ),
          actions: [
            MsButton(label: context.s.actions.cancel, onPressed: () => Navigator.of(context).pop()),
            if (r == null)
              MsButton(
                label: s.check,
                variant: MsButtonVariant.primary,
                loading: _checking,
                onPressed: ready && !_checking ? _check : null,
              )
            else if (r.blocked.isEmpty)
              MsButton(
                label: s.changeTarget,
                variant: MsButtonVariant.primary,
                onPressed: () => Navigator.of(context).pop(r),
              )
            else
              MsButton(
                label: s.changeAndRemove(r.blocked.length),
                variant: MsButtonVariant.danger,
                onPressed: () => Navigator.of(context).pop(r),
              ),
          ],
        );
      },
    );
  }

  Widget _choice(BuildContext context, Pack d) {
    final s = context.s.modpack;
    final latest = _versions?.firstOrNull;
    final found = _loaderVersions;
    return MsColumns(
      minWidth: 200,
      gap: 16,
      children: [
        (
          1,
          MsStack(
            gap: 8,
            children: [
              MsSelect<String>(
                label: 'Minecraft',
                value: _mc,
                options: [
                  for (final v in {...?_versions, d.mcVersion, _mc})
                    MsSelectOption(
                      value: v,
                      label: v == d.mcVersion
                          ? s.current(v)
                          : v == latest
                          ? s.latest(v)
                          : v,
                    ),
                ],
                onChanged: (v) => _pick(mc: v),
              ),
              MsCheckbox(
                value: _releasesOnly,
                label: s.releasesOnly,
                onChanged: (v) {
                  setState(() => _releasesOnly = v);
                  unawaited(_loadVersions());
                },
              ),
            ],
          ),
        ),
        (
          1,
          MsFieldNotes(
            help: found == null
                ? s.checking
                : _loader != Loader.vanilla && found.isEmpty
                ? s.noLoaderVersions
                : [
                    if (_loaderVersion != null)
                      s.loaderVersionPicked(loaderLabel(context, _loader), _loaderVersion!, _mc),
                    if (_loader != d.loader) s.loaderChangeWarn,
                  ].join(' '),
            child: MsSelect<Loader>(
              label: s.loader,
              value: _loader,
              options: [
                for (final l in const [
                  Loader.fabric,
                  Loader.quilt,
                  Loader.neoforge,
                  Loader.forge,
                  Loader.vanilla,
                ])
                  MsSelectOption(
                    value: l,
                    label: l == d.loader
                        ? s.current(loaderLabel(context, l))
                        : loaderLabel(context, l),
                  ),
              ],
              onChanged: (l) => _pick(loader: l),
            ),
          ),
        ),
      ],
    );
  }

  /// The Java this PC needs for the version; null until it is known.
  Widget? _java(BuildContext context) {
    final s = context.s.modpack;
    final ss = widget.mp.space;
    final need = requiredJava(_mc);
    if (ss.javas == null || need == 0) return null;
    final java = pickJava(ss.javas!, need);
    if (java != null && java.major >= need) {
      return MsList(
        children: [
          MsListRow(
            title: s.javaOk(need),
            meta: [s.javaOkText(_mc, need, 'Java ${java.version}')],
            leading: const MsIcon(MsIcons.check),
          ),
        ],
      );
    }
    return MsAlert(
      title: s.javaMissing(need),
      text: s.javaMissingText(_mc, need),
      tone: MsTone.stale,
      actions: [
        MsButton(
          label: s.javaHow,
          icon: MsIcons.globe,
          onPressed: () => widget.mp.openUrl(temurinUrl(need)),
        ),
        MsButton(
          label: s.javaRescan,
          icon: MsIcons.refresh,
          onPressed: () => ss.ensureJava(force: true),
        ),
      ],
    );
  }

  List<Widget> _result(BuildContext context, CompatReport r) {
    final s = context.s.modpack;
    final mp = widget.mp;
    String name(String projectId) => mp.draft?.byProject(projectId)?.name ?? projectId;
    final open = [...r.blocked, ...r.manual];
    return [
      MsStats(
        children: [
          MsStat(value: '${r.ready.length}', label: s.ready(r.target.mcVersion)),
          if (r.blocked.isNotEmpty)
            MsStat(value: '${r.blocked.length}', label: s.blocking(r.blocked.length)),
          if (r.manual.isNotEmpty) MsStat(value: '${r.manual.length}', label: s.toCheck),
        ],
      ),
      if (open.isNotEmpty)
        LazyRows(
          count: open.length,
          row: (context, i) {
            final e = open[i];
            final blocks = !r.manual.contains(e);
            return MsListRow(
              title: modName(e.mod),
              meta: [
                if (!blocks)
                  s.manualReason
                else if (e.blockers.isNotEmpty)
                  blockerText(s, e.blockers.first, name),
              ],
              trailing: MsChip(
                blocks ? s.chipBlocking : s.chipToCheck,
                tone: blocks ? MsChipTone.warning : MsChipTone.plain,
              ),
            );
          },
          builder: (context, rows, {required all}) => MsList(children: rows),
        ),
      MsText(
        s.readyFoot(r.ready.length, r.target.mcVersion, widget.head),
        role: MsTextRole.bodyS,
        tone: MsTextTone.secondary,
      ),
      // instead of removing them now
      if (r.blocked.isNotEmpty)
        MsWrap(
          children: [
            MsButton(
              label: mp.watch != null ? s.watchSet : s.watch,
              icon: MsIcons.bell,
              onPressed: mp.watch != null
                  ? null
                  : () async {
                      await mp.setWatch(_mc, _loader, _loaderVersion);
                      if (mounted) setState(() {});
                    },
            ),
          ],
        ),
    ];
  }
}
