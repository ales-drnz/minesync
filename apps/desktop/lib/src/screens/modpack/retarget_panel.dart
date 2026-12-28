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
import 'mod_dialogs.dart';
import 'mod_labels.dart';

class RetargetPanel extends StatefulWidget {
  const RetargetPanel({super.key, required this.mp, required this.space, required this.onClose});
  final ModpackController mp;
  final SpaceSummary space;
  final VoidCallback onClose;

  /// Check already done to show on opening (tests and previews).
  @visibleForTesting
  static CompatReport? debugReport;

  @override
  State<RetargetPanel> createState() => _RetargetPanelState();
}

class _RetargetPanelState extends State<RetargetPanel> {
  late String _mc = widget.mp.draft!.mcVersion;
  late Loader _loader = widget.mp.draft!.loader;
  String? _loaderVersion;
  List<String>? _versions;
  List<(String, bool)>? _loaderVersions;
  var _releasesOnly = true;
  CompatReport? _report;
  var _checking = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _loaderVersion = widget.mp.draft!.loaderVersion;
    final r = RetargetPanel.debugReport;
    if (r != null) {
      _report = r;
      _mc = r.target.mcVersion;
      _loader = r.target.loader;
      _loaderVersion = r.loaderVersion;
      _loaderVersions = [if (r.loaderVersion != null) (r.loaderVersion!, true)];
      _versions = [r.target.mcVersion, r.from.mcVersion];
      return;
    }
    unawaited(_loadVersions());
    unawaited(_loadLoaderVersions());
    unawaited(widget.mp.space.ensureJava());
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
    try {
      final v = await widget.mp.loaderVersions(_loader, _mc);
      if (!mounted) return;
      setState(() {
        _loaderVersions = v;
        final stable = v.where((e) => e.$2).firstOrNull ?? v.firstOrNull;
        final d = widget.mp.draft!;
        _loaderVersion = d.loader == _loader && d.mcVersion == _mc ? d.loaderVersion : stable?.$1;
      });
    } on Object {
      if (mounted) setState(() => _loaderVersions = const []);
    }
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _error = null;
      _report = null;
    });
    try {
      final r = await widget.mp.checkRetarget(_mc, _loader, _loaderVersion);
      if (mounted) setState(() => _report = r);
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _change({required bool removeBlocked}) async {
    final r = _report;
    if (r == null) return;
    if (r.target.loader != r.from.loader || removeBlocked && r.blocked.isNotEmpty) {
      final ok = await showLoaderChangeDialog(
        context,
        r,
        server: widget.space.name,
        head: widget.space.headN,
      );
      if (!ok) return;
    }
    widget.mp.retarget(r);
    widget.onClose();
  }

  String _name(String projectId) => widget.mp.draft?.byProject(projectId)?.name ?? projectId;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final mp = widget.mp;
    final d = mp.draft!;
    final ss = mp.space;
    final need = requiredJava(_mc);
    final java = pickJava(ss.javas ?? const [], need);
    final javaOk = java != null && (need == 0 || java.major >= need);
    final versions = {...?_versions, d.mcVersion}.toList();
    final latest = _versions?.firstOrNull;
    final lvs = _loaderVersions;
    final r = _report;
    final changed = _mc != d.mcVersion || _loader != d.loader || _loaderVersion != d.loaderVersion;
    return MsPanel(
      title: s.retargetTitle,
      actions: [
        MsButton.icon(
          icon: const MsIcon(MsIcons.x),
          semanticLabel: context.s.actions.cancel,
          size: MsButtonSize.sm,
          variant: MsButtonVariant.ghost,
          onPressed: widget.onClose,
        ),
      ],
      child: MsStack(
        gap: 16,
        children: [
          MsText.small(s.retargetIntro, tone: MsTextTone.secondary),
          Columns(
            minWidth: 280,
            children: [
              (
                1,
                MsField(
                  label: 'Minecraft',
                  help: s.nowOn(d.mcVersion),
                  child: MsStack(
                    gap: 8,
                    children: [
                      MsSelect<String>(
                        semanticLabel: 'Minecraft',
                        value: _mc,
                        options: [
                          for (final v in versions)
                            MsSelectOption(
                              value: v,
                              label: v == d.mcVersion
                                  ? s.current(v)
                                  : v == latest
                                  ? s.latest(v)
                                  : v,
                            ),
                        ],
                        onChanged: (v) {
                          setState(() {
                            _mc = v;
                            _report = null;
                          });
                          unawaited(_loadLoaderVersions());
                        },
                      ),
                      MsSwitch(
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
              ),
              (
                1,
                MsField(
                  label: s.loader,
                  help: lvs == null
                      ? s.checking
                      : _loader != Loader.vanilla && lvs.isEmpty
                      ? s.noLoaderVersions
                      : _loaderVersion != null
                      ? s.loaderVersionPicked(loaderLabel(context, _loader), _loaderVersion!, _mc) +
                            (_loader != d.loader ? ' ${s.loaderChangeWarn}' : '')
                      : null,
                  child: MsSegmented<Loader>(
                    semanticLabel: s.loader,
                    value: _loader,
                    segments: [
                      for (final l in [
                        Loader.vanilla,
                        Loader.fabric,
                        Loader.quilt,
                        Loader.neoforge,
                        Loader.forge,
                      ])
                        MsSegment(value: l, label: loaderLabel(context, l)),
                    ],
                    onChanged: (l) {
                      setState(() {
                        _loader = l;
                        _report = null;
                      });
                      unawaited(_loadLoaderVersions());
                    },
                  ),
                ),
              ),
            ],
          ),
          if (ss.javas != null && need > 0)
            javaOk
                ? MsAlert(
                    title: s.javaOk(need),
                    text: s.javaOkText(_mc, need, 'Java ${java.version}'),
                    tone: MsAlertTone.ok,
                  )
                : MsAlert(
                    title: s.javaMissing(need),
                    text: s.javaMissingText(_mc, need),
                    tone: MsAlertTone.warn,
                    actions: [
                      MsButton(
                        label: s.javaHow,
                        size: MsButtonSize.sm,
                        icon: const MsIcon(MsIcons.globe),
                        onPressed: () => mp.openUrl(temurinUrl(need)),
                      ),
                      MsButton(
                        label: s.javaRescan,
                        size: MsButtonSize.sm,
                        icon: const MsIcon(MsIcons.refresh),
                        onPressed: () => ss.ensureJava(force: true),
                      ),
                    ],
                  ),
          if (_error != null)
            MsAlert(title: s.modrinthDown, text: s.modrinthDownText, tone: MsAlertTone.warn),
          if (_checking) MsRow(children: [const MsSpinner(), MsText(s.checkingMods)]),
          if (r != null) ..._reportView(context, r),
          MsRow(
            gap: 8,
            children: [
              if (r == null)
                MsButton(
                  label: s.check,
                  variant: MsButtonVariant.primary,
                  icon: const MsIcon(MsIcons.search),
                  loading: _checking,
                  onPressed:
                      !changed || _checking || (_loader != Loader.vanilla && _loaderVersion == null)
                      ? null
                      : _check,
                )
              else if (r.blocked.isEmpty)
                MsButton(
                  label: s.changeTarget,
                  variant: MsButtonVariant.primary,
                  onPressed: () => _change(removeBlocked: false),
                )
              else ...[
                MsButton(
                  label: mp.watch != null ? s.watchSet : s.watch,
                  variant: MsButtonVariant.primary,
                  icon: const MsIcon(MsIcons.bell),
                  onPressed: mp.watch != null
                      ? null
                      : () async {
                          await mp.setWatch(_mc, _loader, _loaderVersion);
                          if (mounted) setState(() {});
                        },
                ),
                MsButton(
                  label: s.changeAndRemove(r.blocked.length),
                  variant: MsButtonVariant.danger,
                  onPressed: () => _change(removeBlocked: true),
                ),
              ],
              MsButton(
                label: context.s.actions.cancel,
                variant: MsButtonVariant.ghost,
                onPressed: widget.onClose,
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _reportView(BuildContext context, CompatReport r) {
    final s = context.s.modpack;
    return [
      MsText(s.checkDone(r.entries.length), weight: 700),
      MsRow(
        gap: 8,
        children: [
          MsPill(s.ready(r.ready.length, r.target.mcVersion), tone: MsStatusTone.ok),
          if (r.blocked.isNotEmpty) MsPill(s.blocking(r.blocked.length), tone: MsStatusTone.err),
          if (r.manual.isNotEmpty) MsPill(s.toCheck(r.manual.length), tone: MsStatusTone.warn),
        ],
      ),
      if (r.blocked.isNotEmpty || r.manual.isNotEmpty)
        MsList(
          children: [
            for (final e in r.blocked)
              MsListRow(
                title: modName(e.mod),
                meta: e.blockers.isEmpty ? '' : blockerText(s, e.blockers.first, _name),
                // same pills as the summary above
                trail: MsPill(s.notReady, tone: MsStatusTone.err),
              ),
            for (final e in r.manual)
              MsListRow(
                title: modName(e.mod),
                meta: s.manualReason,
                trail: MsPill(s.chipToCheck, tone: MsStatusTone.warn),
              ),
          ],
        ),
      MsText.small(
        s.readyFoot(r.ready.length, r.target.mcVersion, widget.space.headN),
        tone: MsTextTone.secondary,
      ),
    ];
  }
}
