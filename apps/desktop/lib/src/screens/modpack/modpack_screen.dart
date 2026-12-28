// Mods tab of a server: «Server mods» (installed, updates, Modrinth
// search, version or loader change, changes to apply) and "Pack for
// players". Changes pile up in the bar at the bottom: nothing goes to the
// hub until Apply is pressed. While someone is playing you can search and
// prepare changes, but not apply them.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import '../server/server_tabs.dart';
import 'apply_bar.dart';
import 'client_pack.dart';
import 'installed_list.dart';
import 'mod_labels.dart';
import 'notices.dart';
import 'retarget_panel.dart';
import 'search_tab.dart';
import 'updates_panel.dart';

class ModpackScreen extends StatefulWidget {
  const ModpackScreen({super.key, required this.space, this.client = false});

  final String space;

  /// Opens the pack for players.
  final bool client;

  @override
  State<ModpackScreen> createState() => _ModpackScreenState();
}

class _ModpackScreenState extends State<ModpackScreen> {
  var _retarget = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ModpackScreen old) {
    super.didUpdateWidget(old);
    if (old.space != widget.space) _load();
  }

  void _load() {
    final app = AppStateScope.read(context);
    final ss = app.spaceState(widget.space)..ensureLoaded();
    final mp = app.modpack(widget.space);
    if (mp.phase == PackPhase.idle) {
      unawaited(() async {
        if (!ss.loaded) await ss.refresh();
        await mp.load();
        if (mp.phase == PackPhase.ready && mp.updatesAt == null) await mp.checkUpdates();
      }());
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final sp = app.space(widget.space);
    if (sp == null) return const SizedBox.shrink();
    final mp = app.modpack(sp.id);
    return ListenableBuilder(
      listenable: Listenable.merge([mp, app.spaceState(sp.id)]),
      builder: (context, _) {
        final g = PixelScope.of(context);
        final bar =
            !widget.client &&
            mp.phase == PackPhase.ready &&
            (mp.dirty || mp.applyState is! ApplyIdle);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ScreenBody(
                children: [
                  ServerTabs(space: sp.id, current: ServerTab.mods),
                  _Header(
                    space: sp,
                    mp: mp,
                    client: widget.client,
                    onRetarget: () => setState(() => _retarget = true),
                  ),
                  if (widget.client)
                    ClientPackView(space: sp, mp: mp)
                  else
                    ..._serverView(context, sp, mp),
                ],
              ),
            ),
            // the changes bar always stays at the bottom, outside the scrolling
            if (bar)
              Padding(
                padding: EdgeInsets.fromLTRB(g.d(24), g.d(8), g.d(24), g.d(16)),
                child: PendingBar(space: sp, mp: mp),
              ),
          ],
        );
      },
    );
  }

  List<Widget> _serverView(BuildContext context, SpaceSummary sp, ModpackController mp) {
    final s = context.s.modpack;
    switch (mp.phase) {
      case PackPhase.noFolder:
        return [NoFolderAlert(space: sp, mp: mp)];
      case PackPhase.idle || PackPhase.loading:
        return [
          MsPanel(child: MsRow(children: [const MsSpinner(), MsText(s.loading)])),
        ];
      case PackPhase.recognizing:
        return [
          MsPanel(
            child: MsStack(
              gap: 8,
              children: [
                MsRow(children: [const MsSpinner(), MsText(s.recognizing)]),
                MsText.small(s.recognizingText, tone: MsTextTone.secondary),
              ],
            ),
          ),
        ];
      case PackPhase.noVersion:
        return [MsAlert(title: s.noVersion, text: s.noVersionText, tone: MsAlertTone.warn)];
      case PackPhase.error:
        return [
          if (mp.modrinthDown)
            ModrinthDownAlert(mp: mp)
          else
            MsAlert(
              title: s.loadError,
              text: '${mp.loadError ?? ''}',
              tone: MsAlertTone.err,
              actions: [
                MsButton(label: context.s.actions.retry, onPressed: () => mp.load(force: true)),
              ],
            ),
        ];
      case PackPhase.ready:
        break;
    }
    return [
      // during one's own apply the lock belongs to whoever is applying: no
      // «… is playing» to oneself
      if (mp.locked && !mp.applying) LockedAlert(space: sp, mp: mp),
      if (mp.modrinthDown) ModrinthDownAlert(mp: mp),
      if (mp.watchReady && mp.watch != null)
        MsAlert(title: s.watchReady(mp.watch!.split('|').first), tone: MsAlertTone.ok),
      if (_retarget)
        RetargetPanel(mp: mp, space: sp, onClose: () => setState(() => _retarget = false))
      else
        Columns(
          minWidth: 300,
          equal: false,
          children: [
            (
              3,
              MsStack(
                gap: 24,
                children: [
                  if (mp.draft?.loader == Loader.vanilla && (mp.draft?.mods.isEmpty ?? true))
                    MsAlert(title: s.vanillaTitle, text: s.vanillaText, tone: MsAlertTone.info)
                  else ...[
                    UpdatesPanel(mp: mp),
                    InstalledPanel(mp: mp),
                  ],
                ],
              ),
            ),
            // a mod's detail is a dialog: only the search stays on the right
            (
              2,
              mp.draft?.loader != Loader.vanilla
                  ? SearchPanel(mp: mp, space: sp)
                  : const SizedBox.shrink(),
            ),
          ],
        ),
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.space,
    required this.mp,
    required this.client,
    required this.onRetarget,
  });
  final SpaceSummary space;
  final ModpackController mp;
  final bool client;

  /// Opens the «Change version or loader» panel.
  final VoidCallback onRetarget;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final app = AppStateScope.of(context);
    final p = mp.draft ?? mp.base;
    final w = space.world;
    final mc = p?.mcVersion ?? w?.mcVersion;
    final loader = p?.loader ?? w?.loader;
    final lv = p?.loaderVersion ?? w?.loaderVersion;
    final ready = mp.phase == PackPhase.ready;
    final view = MsSegmented<bool>(
      semanticLabel: s.viewLabel,
      value: client,
      segments: [
        MsSegment(value: false, label: s.viewServer, icon: const MsIcon(MsIcons.server)),
        MsSegment(value: true, label: s.viewClient, icon: const MsIcon(MsIcons.players)),
      ],
      onChanged: (v) => app.go(ModpackRoute(space.id, client: v)),
    );
    // version, loader and (for players) the mod count as flat labels;
    // without a pack the row is not there
    final parts = client && mp.packIsNew
        ? const <String>[]
        : [
            if (mc != null) context.s.world.minecraft(mc),
            if (loader != null && loader != Loader.vanilla)
              [loaderLabel(context, loader), ?lv].join(' '),
            if (client)
              s.forPlayersCount(p?.mods.where((m) => !m.disabled && m.side.onClient).length ?? 0),
          ];
    final info = parts.isEmpty ? null : MsMeta(parts);
    final change = !client && ready
        ? MsButton(
            label: s.retarget,
            size: MsButtonSize.sm,
            icon: const MsIcon(MsIcons.refresh),
            onPressed: onRetarget,
          )
        : null;
    // the view with version and loader below; «Change» on the right, or
    // underneath everything if the window is narrow
    final left = MsStack(
      gap: 8,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [view, ?info],
    );
    return LayoutBuilder(
      builder: (context, box) => change == null
          ? left
          : box.maxWidth < PixelScope.of(context).d(640)
          ? MsStack(gap: 12, crossAxisAlignment: CrossAxisAlignment.start, children: [left, change])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Align(alignment: Alignment.topLeft, child: left),
                ),
                SizedBox(width: PixelScope.of(context).d(16)),
                change,
              ],
            ),
    );
  }
}
