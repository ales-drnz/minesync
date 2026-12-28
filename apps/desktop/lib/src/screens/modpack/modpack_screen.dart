// Mods tab of a server: «Server mods» (updates, installed, Modrinth search or
// the detail of a mod beside them, changes to apply) and "Players pack".
// Changes pile up in the bar at the bottom: nothing goes to the hub until Apply
// is pressed. While someone is playing you can search and prepare changes, but
// not apply them.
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
import 'mod_detail.dart';
import 'notices.dart';
import 'retarget_dialog.dart';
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
  /// The mod whose detail is beside the list.
  String? _open;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ModpackScreen old) {
    super.didUpdateWidget(old);
    if (old.space != widget.space) {
      _open = null;
      _load();
    }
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
        final pad = pagePadding(context);
        final head = [
          ServerTabs(space: sp.id, current: ServerTab.mods),
          _Header(space: sp, mp: mp, client: widget.client),
        ];
        final bar =
            !widget.client &&
            mp.phase == PackPhase.ready &&
            (mp.dirty || mp.applyState is! ApplyIdle);
        Widget body(double height) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: widget.client
                  ? ScreenBody(
                      children: [
                        ...head,
                        ClientPackView(space: sp, mp: mp),
                      ],
                    )
                  : LayoutBuilder(builder: (context, box) => _server(context, box, sp, mp, head)),
            ),
            // the changes bar always stays at the bottom, outside the scrolling;
            // in a low window it takes at most half
            if (bar)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: height / 2),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(pad, g.d(8), pad, g.d(16)),
                  child: FocusTraversalGroup(
                    child: PendingBar(space: sp, mp: mp),
                  ),
                ),
              ),
          ],
        );
        return LayoutBuilder(builder: (context, box) => body(box.maxHeight));
      },
    );
  }

  Widget _server(
    BuildContext context,
    BoxConstraints box,
    SpaceSummary sp,
    ModpackController mp,
    List<Widget> head,
  ) {
    final g = PixelScope.of(context);
    final pad = pagePadding(context);
    final width = (box.maxWidth - 2 * pad).clamp(0.0, g.d(MsWidths.page));
    final end = box.maxWidth - pad - width;
    final gap = g.d(32);
    final notice = _notice(context, sp, mp);
    // the list with the search, or the detail of a mod, at its right
    final split = notice == null && (width - gap) * 2 / 5 >= g.d(300);
    final open = split && _open != null ? mp.draft!.byKey(_open!) : null;
    final notices = [
      if (notice != null)
        notice
      else ...[
        // during one's own apply the lock belongs to whoever is applying: no
        // «… is playing» to oneself
        if (mp.locked && !mp.applying) LockedAlert(space: sp, mp: mp),
        if (mp.modrinthDown) ModrinthDownAlert(mp: mp),
        if (mp.watchReady && mp.watch != null)
          MsAlert(
            title: context.s.modpack.watchReady(mp.watch!.split('|').first),
            tone: MsTone.free,
          ),
      ],
    ];
    Widget lists() => MsStack(
      gap: 32,
      children: [
        UpdatesPanel(mp: mp),
        InstalledPanel(
          mp: mp,
          open: open?.key,
          onOpen: (key) => split
              ? setState(() => _open = key)
              : unawaited(showModDetailDialog(context, mp, key)),
        ),
      ],
    );
    Widget search() => SearchPanel(mp: mp, space: sp);
    Widget part(Widget child) => SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.only(top: g.d(16)),
        child: FocusTraversalGroup(child: child),
      ),
    );
    return FocusTraversalGroup(
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad, pad, end, g.d(8)),
            sliver: SliverToBoxAdapter(child: MsStack(gap: 24, children: [...head, ...notices])),
          ),
          if (notice == null)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 0, end, pad),
              sliver: !split
                  ? part(MsStack(gap: 32, children: [lists(), search()]))
                  : SliverCrossAxisGroup(
                      slivers: [
                        SliverCrossAxisExpanded(flex: 3, sliver: part(lists())),
                        SliverConstrainedCrossAxis(
                          maxExtent: gap,
                          sliver: const SliverToBoxAdapter(),
                        ),
                        SliverCrossAxisExpanded(
                          flex: 2,
                          sliver: open == null
                              ? part(search())
                              // it stays on the screen while the list scrolls
                              : PinnedHeaderSliver(
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(vertical: g.d(16)),
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxHeight: (box.maxHeight - g.d(32)).clamp(
                                          0.0,
                                          double.infinity,
                                        ),
                                      ),
                                      child: ModDetailPane(
                                        key: ValueKey(open.key),
                                        mp: mp,
                                        mod: open,
                                        onClose: () => setState(() => _open = null),
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ],
                    ),
            ),
        ],
      ),
    );
  }

  /// What there is instead of the mods; null when they can be shown.
  Widget? _notice(BuildContext context, SpaceSummary sp, ModpackController mp) {
    final s = context.s.modpack;
    return switch (mp.phase) {
      PackPhase.noFolder => NoFolder(space: sp, mp: mp),
      PackPhase.idle || PackPhase.loading => LoadingNote(s.loading),
      PackPhase.recognizing => MsStack(
        gap: 8,
        children: [
          LoadingNote(s.recognizing),
          MsText(s.recognizingText, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
        ],
      ),
      PackPhase.noVersion => MsAlert(title: s.noVersion, text: s.noVersionText, tone: MsTone.stale),
      PackPhase.error when mp.modrinthDown => ModrinthDownAlert(mp: mp),
      PackPhase.error => MsAlert(
        title: s.loadError,
        text: '${mp.loadError ?? ''}',
        tone: MsTone.error,
        actions: [MsButton(label: context.s.actions.retry, onPressed: () => mp.load(force: true))],
      ),
      PackPhase.ready when mp.draft!.loader == Loader.vanilla && mp.draft!.mods.isEmpty =>
        MsEmptyState(icon: MsIcons.mods, title: s.vanillaTitle, text: s.vanillaText),
      PackPhase.ready => null,
    };
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.space, required this.mp, required this.client});
  final SpaceSummary space;
  final ModpackController mp;
  final bool client;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final world = context.s.world;
    final app = AppStateScope.of(context);
    // the pack knows better than the hub, also what is about to change
    final p = mp.draft ?? mp.base;
    final w = space.world;
    final mc = p?.mcVersion ?? w?.mcVersion;
    final loader = p?.loader ?? w?.loader;
    return MsStack(
      gap: 24,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MsPageHead(
          title: s.tab,
          text: [
            space.name,
            if (mc != null) world.minecraft(mc),
            if (loader != null && loader != Loader.vanilla)
              world.loader(loader.name, p?.loaderVersion ?? w?.loaderVersion),
          ].join(', '),
          actions: [
            if (!client && mp.phase == PackPhase.ready)
              MsButton(
                label: s.retarget,
                icon: MsIcons.refresh,
                onPressed: () => changeTarget(context, mp, space),
              ),
          ],
        ),
        MsSegmented<bool>(
          semanticLabel: s.viewLabel,
          value: client,
          segments: [
            MsSegment(value: false, label: s.viewServer, icon: MsIcons.server),
            MsSegment(value: true, label: s.viewClient, icon: MsIcons.players),
          ],
          onChanged: (v) => app.go(ModpackRoute(space.id, client: v)),
        ),
      ],
    );
  }
}
