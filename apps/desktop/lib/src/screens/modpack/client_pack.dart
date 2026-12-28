// Pack for the players in the Mod tab: state on this PC (not ready, outdated
// compared to the server head, ready), Prism Launcher (one-click import, or
// the link to download it), profile in the official launcher, what is inside
// (required, optional with the choice for this PC, server-only) and the state
// of the vanilla server. MineSync does not launch Minecraft: it prepares the
// instance, Prism or the launcher starts it.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show JoinMain, joinAddresses;

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/launcher_profile.dart';
import '../common.dart';
import '../lazy_rows.dart';
import 'mod_labels.dart';
import 'notices.dart';

/// Official Prism Launcher website.
const prismSite = 'https://prismlauncher.org/download/';

enum _CpFilter { all, required, optional, server }

class ClientPackView extends StatefulWidget {
  const ClientPackView({super.key, required this.space, required this.mp});
  final SpaceSummary space;
  final ModpackController mp;

  @override
  State<ClientPackView> createState() => _ClientPackViewState();
}

class _ClientPackViewState extends State<ClientPackView> {
  var _filter = _CpFilter.all;
  LauncherProfileResult? _profile;

  @override
  void initState() {
    super.initState();
    if (widget.mp.prismFound == null) unawaited(widget.mp.findPrism());
  }

  String _address(SpaceSummary sp) => joinAddresses(sp).main ?? sp.name;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final mp = widget.mp;
    final sp = widget.space;
    final pack = mp.base;
    if (mp.phase == PackPhase.noFolder) return NoFolderAlert(space: sp, mp: mp);
    if (mp.phase != PackPhase.ready || pack == null) {
      return LoadingNote(s.loading);
    }
    if (pack.loader == Loader.vanilla && pack.mods.isEmpty) {
      return MsEmptyState(
        title: s.cpVanilla,
        text: s.cpVanillaText(sp.name, pack.mcVersion, _address(sp)),
        icon: MsIcons.mods,
        action: MsButton(
          label: context.s.actions.copyAddress,
          icon: MsIcons.copy,
          onPressed: () => copyText(context, _address(sp), done: s.copied),
        ),
      );
    }
    if (mp.packIsNew) {
      return MsEmptyState(
        title: s.cpNoPack,
        text: s.cpNoPackText,
        icon: MsIcons.mods,
        action: MsButton(
          label: s.goServerMods,
          variant: MsButtonVariant.primary,
          icon: MsIcons.server,
          onPressed: () => AppStateScope.read(context).go(ModpackRoute(sp.id)),
        ),
      );
    }
    final ss = mp.space;
    final head = sp.headN;
    final mine = ss.baseN ?? 0;
    final inst = mp.clientInstall;
    final where = inst?.target == 'launcher' ? s.official : s.prism;
    final active = pack.mods.where((m) => !m.disabled).toList();
    final required = [
      for (final m in active)
        if (m.side.onClient && !m.optional) m,
    ];
    final optional = [
      for (final m in active)
        if (m.side.onClient && m.optional) m,
    ];
    final serverOnly = [
      for (final m in active)
        if (m.side == PackSide.server) m,
    ];
    final missing = [
      for (final m in [...required, ...optional])
        if (m.source == PackSource.curseforge && !(m.curseforge?.allowDistribution ?? false)) m,
    ];
    final chosen = mp.chosenOptional;
    return MsStack(
      gap: 24,
      children: [
        // state on this PC
        if (!mp.clientReady && mine < head)
          MsAlert(
            title: s.localBehind,
            text: s.localBehindText(mine, head),
            tone: MsTone.stale,
            actions: [
              MsButton(
                label: s.localDownload,
                icon: MsIcons.download,
                onPressed: ss.busy
                    ? null
                    : () async {
                        await ss.pull();
                        await mp.load(force: true);
                      },
              ),
            ],
          )
        else if (inst == null)
          MsAlert(title: s.cpNotReady, text: s.cpNotReadyText, tone: MsTone.play)
        else if (inst.n < head)
          _Outdated(mp: mp, where: where, mine: inst.n, head: head)
        else
          MsAlert(
            title: s.cpReady,
            text: s.cpReadyText(where, inst.n, _address(sp)),
            tone: MsTone.free,
          ),
        if (mp.exported != null)
          MsAlert(title: s.exportedTitle, text: s.exportedText(mp.exported!), tone: MsTone.free),
        if (_profile != null)
          MsAlert(
            title: s.profileDone(_profile!.gameDir),
            text: s.profileBackup(_profile!.backup),
            tone: MsTone.free,
          ),
        if (mp.clientError != null)
          MsAlert(title: s.cpError, text: '${mp.clientError}', tone: MsTone.error),
        if (missing.isNotEmpty)
          MsAlert(
            title: s.missingTitle,
            text: s.missingText(missing.map(modName).join(', ')),
            tone: MsTone.stale,
            // one page to open for each mod
            body: MsWrap(
              children: [
                for (final m in missing)
                  if (m.curseforge?.pageUrl case final url?)
                    MsButton(
                      label: '${s.openPage}: ${modName(m)}',
                      icon: MsIcons.globe,
                      onPressed: () => mp.openUrl(url),
                    ),
              ],
            ),
          ),
        MsAlert(title: s.cpNoLaunch, text: s.cpNoLaunchText, tone: MsTone.play),
        MsColumns(
          children: [
            (1, _PrismPanel(mp: mp, address: _address(sp))),
            (1, _LauncherPanel(mp: mp, space: sp, onDone: (r) => setState(() => _profile = r))),
          ],
        ),
        MsStack(
          gap: 8,
          children: [
            MsSectionHead(
              s.contents,
              trailing: MsText(
                s.contentsFrom(mine),
                role: MsTextRole.bodyS,
                tone: MsTextTone.secondary,
              ),
            ),
            MsStack(
              gap: 16,
              children: [
                MsSegmented<_CpFilter>(
                  semanticLabel: s.contents,
                  value: _filter,
                  segments: [
                    MsSegment(value: _CpFilter.all, label: s.cpAll, count: '${active.length}'),
                    MsSegment(
                      value: _CpFilter.required,
                      label: s.cpRequired,
                      count: '${required.length}',
                    ),
                    MsSegment(
                      value: _CpFilter.optional,
                      label: s.cpOptional,
                      count: '${optional.length}',
                    ),
                    MsSegment(
                      value: _CpFilter.server,
                      label: s.cpServerOnly,
                      count: '${serverOnly.length}',
                    ),
                  ],
                  onChanged: (f) => setState(() => _filter = f),
                ),
                if (_filter == _CpFilter.all || _filter == _CpFilter.required)
                  _Group(
                    title: '${s.cpRequired} (${required.length})',
                    foot: s.requiredFoot(required.length),
                    mods: required,
                    row: (m) => MsListRow(
                      title: modName(m),
                      meta: [modVersion(m)],
                      trailing: sideMarker(context, m.side),
                    ),
                  ),
                if ((_filter == _CpFilter.all || _filter == _CpFilter.optional) &&
                    optional.isNotEmpty)
                  _Group(
                    title: '${s.cpOptional} (${optional.length})',
                    foot: s.optionalFoot,
                    mods: optional,
                    row: (m) => MsCheckbox(
                      value: chosen.contains(m.key),
                      label: modName(m),
                      description: '${modVersion(m)}, ${s.iWantIt}',
                      trailing: sideMarker(context, m.side),
                      onChanged: (v) => mp.chooseOptional(m.key, v),
                    ),
                  ),
                if ((_filter == _CpFilter.all || _filter == _CpFilter.server) &&
                    serverOnly.isNotEmpty)
                  _Group(
                    title: '${s.cpServerOnly} (${serverOnly.length})',
                    foot: s.serverOnlyFoot(serverOnly.length),
                    mods: serverOnly,
                    row: (m) => MsListRow(
                      title: modName(m),
                      meta: [m.source == PackSource.manual ? s.chipManual : modVersion(m)],
                      trailing: sideMarker(context, m.side),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.foot, required this.mods, required this.row});
  final String title;
  final String foot;
  final List<PackMod> mods;
  final Widget Function(PackMod m) row;

  @override
  Widget build(BuildContext context) => MsStack(
    gap: 8,
    children: [
      MsText(title, strong: true),
      LazyRows(
        count: mods.length,
        row: (context, i) => row(mods[i]),
        builder: (context, rows, {required all}) => MsList(children: rows),
      ),
      MsText(foot, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
    ],
  );
}

/// The prepared pack is older than the head: what changes.
class _Outdated extends StatelessWidget {
  const _Outdated({required this.mp, required this.where, required this.mine, required this.head});
  final ModpackController mp;
  final String where;
  final int mine;
  final int head;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final old = mp.clientSnapshot;
    final now = mp.base;
    final lines = old == null || now == null
        ? const <String>[]
        : changeLines(context, PackDiff(_clientOnly(old), _clientOnly(now)));
    return MsAlert(
      title: s.cpOutdated(where, mine, head),
      text: [s.cpOutdatedText, if (lines.isNotEmpty) lines.join(', ')].join(' '),
      tone: MsTone.stale,
      actions: [
        MsButton(
          label: s.cpUpdateIn(where),
          size: MsButtonSize.medium,
          variant: MsButtonVariant.primary,
          loading: mp.clientBusy != null,
          onPressed: mp.clientBusy != null || !mp.clientReady
              ? null
              : () => mp.clientInstall?.target == 'launcher'
                    ? mp.createProfile()
                    : mp.exportMrpack(target: mp.prismFound == true ? 'prism' : 'file'),
        ),
      ],
    );
  }

  /// Only the mods that go on the players' PC.
  static Pack _clientOnly(Pack p) => p.copyWith(mods: p.mods.where((m) => m.side.onClient));
}

class _PrismPanel extends StatelessWidget {
  const _PrismPanel({required this.mp, required this.address});
  final ModpackController mp;
  final String address;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final found = mp.prismFound;
    final busy = mp.clientBusy;
    final can = mp.clientReady && busy == null;
    final export = MsButton(
      label: '${s.exportMrpack}…',
      icon: MsIcons.download,
      loading: busy == 'export',
      onPressed: can ? () => mp.exportMrpack() : null,
    );
    if (found == false) {
      return MsStack(
        gap: 8,
        children: [
          MsSectionHead(s.prismMissing),
          MsStack(
            gap: 12,
            children: [
              MsText(s.prismMissingText),
              MsWrap(
                children: [
                  MsButton(
                    label: s.prismDownload,
                    variant: MsButtonVariant.primary,
                    icon: MsIcons.globe,
                    onPressed: () => mp.openUrl(prismSite),
                  ),
                  MsButton(
                    label: s.javaRescan,
                    variant: MsButtonVariant.text,
                    icon: MsIcons.refresh,
                    onPressed: mp.findPrism,
                  ),
                ],
              ),
              MsText(s.prismMissingFoot, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
              MsWrap(gap: 12, children: [export]),
            ],
          ),
        ],
      );
    }
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(
          s.prism,
          trailing: found == true
              ? MsStateMark(icon: MsIcons.check, label: s.prismFound, tone: MsTone.free)
              : null,
        ),
        MsStack(
          gap: 12,
          children: [
            MsText('${s.prismText} (${s.prismRecommended})'),
            MsText('1. ${s.prismStep1}', role: MsTextRole.bodyS),
            MsText('2. ${s.prismStep2}', role: MsTextRole.bodyS),
            MsText('3. ${s.prismStep3(address)}', role: MsTextRole.bodyS),
            MsWrap(
              children: [
                MsButton(
                  label: s.openInPrism,
                  variant: MsButtonVariant.primary,
                  icon: MsIcons.play,
                  loading: busy == 'prism',
                  onPressed: can && found == true ? () => mp.exportMrpack(target: 'prism') : null,
                ),
                export,
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _LauncherPanel extends StatelessWidget {
  const _LauncherPanel({required this.mp, required this.space, required this.onDone});
  final ModpackController mp;
  final SpaceSummary space;
  final void Function(LauncherProfileResult r) onDone;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final app = AppStateScope.of(context);
    final p = mp.base!;
    final dir = mp.launcherDir;
    final supported =
        p.loader == Loader.vanilla || p.loader == Loader.fabric || p.loader == Loader.quilt;
    final loader = [loaderLabel(context, p.loader), ?p.loaderVersion].join(' ');
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(s.official),
        MsStack(
          gap: 12,
          children: [
            if (dir == null)
              MsText(s.officialMissing, tone: MsTextTone.secondary)
            else if (!supported)
              MsText(s.officialUnsupported, tone: MsTextTone.secondary)
            else ...[
              MsText(s.officialText(loader, p.mcVersion)),
              MsFacts([
                MsFact(s.profileTerm, s.profileValue(space.name)),
                MsFact(s.folderTerm, app.displayPath('$dir/minesync/${space.id}')),
                MsFact(s.updatesTerm, s.updatesValue),
              ]),
              MsWrap(
                gap: 12,
                children: [
                  MsButton(
                    label: s.createProfile,
                    icon: MsIcons.user,
                    loading: mp.clientBusy == 'launcher',
                    onPressed: mp.clientReady && mp.clientBusy == null
                        ? () async {
                            final r = await mp.createProfile();
                            if (r != null) onDone(r);
                          }
                        : null,
                  ),
                  MsText(s.closeLauncherFirst, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
                ],
              ),
            ],
          ],
        ),
      ],
    );
  }
}
