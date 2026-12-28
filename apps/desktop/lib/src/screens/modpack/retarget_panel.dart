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
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(
          s.retargetTitle,
          trailing: MsButton.icon(
            icon: MsIcons.x,
            label: context.s.actions.cancel,
            size: MsButtonSize.small,
            variant: MsButtonVariant.text,
            onPressed: widget.onClose,
          ),
        ),
        MsStack(
          gap: 16,
          children: [
            MsText(s.retargetIntro, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
            MsColumns(
              minWidth: 280,
              children: [
                (
                  1,
                  MsFieldNotes(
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
                ),
                (
                  1,
                  MsFieldNotes(
                    label: s.loader,
                    help: lvs == null
                        ? s.checking
                        : _loader != Loader.vanilla && lvs.isEmpty
                        ? s.noLoaderVersions
                        : _loaderVersion != null
                        ? s.loaderVersionPicked(
                                loaderLabel(context, _loader),
                                _loaderVersion!,
                                _mc,
                              ) +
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
                      tone: MsTone.free,
                    )
                  : MsAlert(
                      title: s.javaMissing(need),
                      text: s.javaMissingText(_mc, need),
                      tone: MsTone.stale,
                      actions: [
                        MsButton(
                          label: s.javaHow,
                          icon: MsIcons.globe,
                          onPressed: () => mp.openUrl(temurinUrl(need)),
                        ),
                        MsButton(
                          label: s.javaRescan,
                          icon: MsIcons.refresh,
                          onPressed: () => ss.ensureJava(force: true),
                        ),
                      ],
                    ),
            if (_error != null)
              MsAlert(title: s.modrinthDown, text: s.modrinthDownText, tone: MsTone.stale),
            if (_checking) LoadingNote(s.checkingMods),
            if (r != null) ..._reportView(context, r),
            MsWrap(
              children: [
                if (r == null)
                  MsButton(
                    label: s.check,
                    variant: MsButtonVariant.primary,
                    icon: MsIcons.search,
                    loading: _checking,
                    onPressed:
                        !changed ||
                            _checking ||
                            (_loader != Loader.vanilla && _loaderVersion == null)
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
                    icon: MsIcons.bell,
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
                  variant: MsButtonVariant.text,
                  onPressed: widget.onClose,
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _reportView(BuildContext context, CompatReport r) {
    final s = context.s.modpack;
    return [
      MsText(s.checkDone(r.entries.length), strong: true),
      MsWrap(
        children: [
          MsStateMark(
            icon: MsIcons.check,
            label: s.ready(r.ready.length, r.target.mcVersion),
            tone: MsTone.free,
          ),
          if (r.blocked.isNotEmpty)
            MsStateMark(icon: MsIcons.x, label: s.blocking(r.blocked.length), tone: MsTone.error),
          if (r.manual.isNotEmpty)
            MsStateMark(icon: MsIcons.warn, label: s.toCheck(r.manual.length), tone: MsTone.stale),
        ],
      ),
      if (r.blocked.isNotEmpty || r.manual.isNotEmpty)
        MsList(
          children: [
            for (final e in r.blocked)
              MsListRow(
                title: modName(e.mod),
                meta: [e.blockers.isEmpty ? '' : blockerText(s, e.blockers.first, _name)],
                // same pills as the summary above
                trailing: MsStateMark(icon: MsIcons.x, label: s.notReady, tone: MsTone.error),
              ),
            for (final e in r.manual)
              MsListRow(
                title: modName(e.mod),
                meta: [s.manualReason],
                trailing: MsStateMark(icon: MsIcons.warn, label: s.chipToCheck, tone: MsTone.stale),
              ),
          ],
        ),
      MsText(
        s.readyFoot(r.ready.length, r.target.mcVersion, widget.space.headN),
        role: MsTextRole.bodyS,
        tone: MsTextTone.secondary,
      ),
    ];
  }
}
