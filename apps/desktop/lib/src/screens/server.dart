// Overview of a server: header with modpack and «More» menu (download,
// upload, verify, open folder), the «Play» panel depending on who holds the
// lock (free, someone else, stale, me), how to join (pack for players,
// address), what is on this PC with its settings (folder, Java, memory,
// shutdown) and the transfer in progress.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';
import '../state/space_state.dart';
import 'common.dart';
import 'dialogs.dart';

class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key, required this.space});

  /// Id of the space.
  final String space;

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> {
  @override
  void initState() {
    super.initState();
    _loadAfterFrame();
  }

  @override
  void didUpdateWidget(ServerScreen old) {
    super.didUpdateWidget(old);
    if (old.space != widget.space) _loadAfterFrame();
  }

  /// Reads notify immediately: never during build (the Home cards also
  /// listen to the same server).
  void _loadAfterFrame() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _load();
  });

  void _load() {
    final app = AppStateScope.read(context);
    final ss = app.spaceState(widget.space)..ensureLoaded();
    // hub session settings (automatic shutdown)
    unawaited(app.loadDetails(widget.space));
    // Java is also searched before a folder is linked: otherwise
    // «On your PC» would stay stuck on «Searching for Java on this PC…»
    if (app.space(widget.space)?.profile == Profile.minecraft) {
      unawaited(ss.ensureJava());
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final sp = app.space(widget.space);
    if (sp == null) return _Gone(id: widget.space);
    final ss = app.spaceState(sp.id);
    return ListenableBuilder(
      listenable: ss,
      builder: (context, _) {
        _maybeLoadHistory(app, sp, ss);
        final online = app.connection == Connection.online;
        final view = lockViewOf(sp, app.me);
        return ScreenBody(
          children: [
            ServerTabs(space: sp.id, current: ServerTab.overview),
            _Header(space: sp, state: ss, view: view),
            switch (view) {
              LockView.free => _FreePanel(space: sp, state: ss, online: online),
              LockView.play => _OtherPanel(space: sp),
              LockView.stale => _StalePanel(space: sp),
              LockView.mine => _MinePanel(space: sp),
            },
            if (view == LockView.stale && sp.head != null && sp.lock?.memberId != app.me?.id)
              _WorldWhere(space: sp),
            if (_visible(ss.outcome)) _Outcome(state: ss),
            if (ss.transfer != null) _TransferPanel(space: sp, state: ss),
            _PcPanel(space: sp, state: ss),
          ],
        );
      },
    );
  }

  /// Re-reads the history when the head changes (after a save).
  void _maybeLoadHistory(AppState app, SpaceSummary sp, SpaceState ss) {
    final head = sp.head?.n;
    if (head == null || ss.historyLoading || ss.historyError != null) return;
    if (ss.history.isNotEmpty && ss.history.first.n == head) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ss.loadHistory());
    });
  }

  static bool _visible(SpaceOutcome? o) => switch (o) {
    null => false,
    PullDone(:final background) => !background,
    OpFailed(:final background, :final error) =>
      !background && !(error is SyncException && error.kind == SyncErrorKind.cancelled),
    _ => true,
  };
}

class _Gone extends StatelessWidget {
  const _Gone({required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s;
    final t = s.sync.errSpaceGone;
    return ScreenBody(
      children: [
        MsPanel(
          child: MsEmptyState(
            title: t[0].toUpperCase() + t.substring(1),
            art: const MsArt(MsArts.crackedBlock),
            error: true,
            action: MsButton(
              label: s.shell.home,
              icon: const MsIcon(MsIcons.home),
              onPressed: () => app.go(const HomeRoute()),
            ),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.space, required this.state, required this.view});
  final SpaceSummary space;
  final SpaceState state;
  final LockView view;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.server;
    final g = PixelScope.of(context);
    final l = state.layout;
    // the copy on this PC if there is one, otherwise what the hub knows of HEAD
    final w = space.world;
    final loader = l?.loader ?? w?.loader?.name;
    final loaderVersion = l?.loader != null ? l?.loaderVersion : w?.loaderVersion;
    final mcVersion = l?.mcVersion ?? w?.mcVersion;
    final mods = l != null && state.scan.exists ? state.scan.mods : (w?.mods ?? 0);
    final canSync = state.linked && !state.busy && app.connection == Connection.online;
    return Row(
      children: [
        // 64 like the server icon in the web hub, 16 from the text
        ServerTile(id: space.id, size: 64, iconUrl: serverIconUrl(app, space.id, space.head?.n)),
        SizedBox(width: g.d(16)),
        Expanded(
          child: MsStack(
            gap: 8,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MsText.h2(space.name),
              // same order as the web hub: Minecraft, loader, mods
              MsRow(
                gap: 8,
                children: [
                  if (space.profile == Profile.generic) MsChip(context.s.world.genericFolder),
                  if (mcVersion != null) MsChip(context.s.world.minecraft(mcVersion)),
                  if (loader != null && loader != 'vanilla')
                    MsChip(context.s.world.loader(loader, loaderVersion)),
                  if (mods > 0)
                    MsChip(context.s.world.mods(mods), icon: const MsIcon(MsIcons.mods)),
                ],
              ),
            ],
          ),
        ),
        SizedBox(width: g.d(16)),
        MsMenuButton(
          label: s.more,
          items: [
            MsMenuItem(
              label: s.pull,
              icon: const MsIcon(MsIcons.download),
              onSelected: canSync ? state.pull : null,
            ),
            MsMenuItem(
              label: s.push,
              icon: const MsIcon(MsIcons.upload),
              onSelected: canSync && view == LockView.free ? state.push : null,
            ),
            MsMenuItem(
              label: s.verify,
              icon: const MsIcon(MsIcons.shield),
              onSelected: canSync ? state.verify : null,
            ),
            MsMenuItem(
              label: s.openFolder,
              icon: const MsIcon(MsIcons.folder),
              onSelected: state.folder != null ? state.openFolder : null,
            ),
            if (view == LockView.play && (app.me?.admin ?? false))
              MsMenuItem(
                label: s.forceAdmin,
                icon: const MsIcon(MsIcons.unlock),
                onSelected: () => showForceDialog(context, space.id),
              ),
          ],
        ),
      ],
    );
  }
}

/// Raised panel of the server state, compact like a setting row: on the
/// left a title and a line of text, on the right a short piece of
/// information ([value]), the secondary button and the main one, with the
/// same margin above, below and on the right. All states have the same
/// shape: when the state changes the content below does not jump.
class _PlayFrame extends StatelessWidget {
  const _PlayFrame({
    required this.label,
    required this.title,
    required this.text,
    this.value,
    this.monoValue = false,
    this.secondary,
    this.primary,
  });
  final String label;
  final Widget title;
  final String text;
  final String? value;

  /// [value] in monospace (an address).
  final bool monoValue;
  final Widget? secondary;
  final Widget? primary;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final left = MsStack(
      gap: 4,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        MsText(text, tone: MsTextTone.secondary),
      ],
    );
    final right = MsRow(
      gap: 12,
      wrap: false,
      children: [
        if (value != null)
          monoValue
              ? MsText.mono(value!, weight: 700)
              : MsText.small(value!, tone: MsTextTone.secondary),
        ?secondary,
        ?primary,
      ],
    );
    return MsPanel(
      raised: true,
      semanticLabel: label,
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth < g.d(720)
            ? MsStack(
                gap: 12,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [left, right],
              )
            : Row(
                children: [
                  Expanded(child: left),
                  SizedBox(width: g.d(24)),
                  right,
                ],
              ),
      ),
    );
  }
}

class _FreePanel extends StatelessWidget {
  const _FreePanel({required this.space, required this.state, required this.online});
  final SpaceSummary space;
  final SpaceState state;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final head = space.head;
    final pending = state.pending;
    // what happens when pressing Play when there is something to wait for,
    // otherwise the last save
    final value = !state.linked && head != null
        ? s.firstDownload(strings.fmt.size(head.stats.size))
        : pending != null
        ? s.toDownload(pending.files)
        : head != null
        ? '${s.lastSave}: ${s.lastSaveValue(head.author, strings.fmt.ago(app.localTime(head.ts), app.now()))}'
        : null;
    return _PlayFrame(
      label: strings.actions.play,
      title: MsRow(gap: 12, children: [MsText.h3(s.freeTitle), lockBadge(context, space)]),
      text: s.freeText(space.name),
      value: value,
      primary: MsButton(
        label: strings.actions.play,
        variant: MsButtonVariant.primary,
        size: MsButtonSize.lg,
        icon: const MsIcon(MsIcons.play),
        onPressed: online ? () => startPlay(app, state.id) : null,
      ),
    );
  }
}

class _OtherPanel extends StatelessWidget {
  const _OtherPanel({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final l = space.lock!;
    final since = strings.fmt.duration(app.now().difference(app.localTime(l.since)));
    final notify = app.notifyWhenFree(space.id);
    // the address to join (fixed with DNS, otherwise the host's IP) on the
    // right with «Copy»; forcing (admin) is in the «More» menu
    final addrs = joinAddresses(space);
    final address = addrs.fixed ?? addrs.direct;
    return _PlayFrame(
      label: s.playingTitle(l.name),
      title: MsRow(gap: 12, children: [MsAvatar(l.name), MsText.h3(s.playingTitle(l.name))]),
      text: s.playingText(since, l.info.players.length),
      value: address,
      monoValue: true,
      secondary: address == null
          ? null
          : MsButton(
              label: strings.actions.copy,
              // as tall as the main action beside it
              size: MsButtonSize.lg,
              icon: const MsIcon(MsIcons.copy),
              semanticLabel: s.copyAddressLabel(address),
              onPressed: () => copyText(context, address, strings.actions.copied),
            ),
      primary: MsButton(
        label: notify ? s.notifyOn : s.notifyMe,
        size: MsButtonSize.lg,
        variant: notify ? MsButtonVariant.secondary : MsButtonVariant.primary,
        icon: MsIcon(notify ? MsIcons.check : MsIcons.bell),
        onPressed: () => app.setNotifyWhenFree(space.id, !notify),
      ),
    );
  }
}

class _StalePanel extends StatelessWidget {
  const _StalePanel({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final f = strings.fmt;
    final l = space.lock!;
    final now = app.now();
    final beat = app.localTime(l.lastBeat);
    // the hung session is one's own (MineSync closed while hosting): resume
    // without the confirmations for forcing someone else
    if (app.me != null && l.memberId == app.me!.id) {
      return _PlayFrame(
        label: s.staleMineTitle,
        title: MsText.h3(s.staleMineTitle),
        text: s.staleMineText,
        value: s.lastSignal(f.ago(beat, now)),
        // yellow: resumes an interrupted session, not a normal Play
        primary: MsButton(
          label: s.resume,
          variant: MsButtonVariant.warn,
          size: MsButtonSize.lg,
          icon: const MsIcon(MsIcons.play),
          onPressed: app.connection == Connection.online
              ? () => startPlay(app, space.id, force: true, expect: l)
              : null,
        ),
      );
    }
    // what is safe and what is not is in the «Where the world is» panel
    return _PlayFrame(
      label: s.staleTitle(l.name),
      title: MsText.h3(s.staleTitle(l.name)),
      text: s.staleText(f.clockOn(beat, now), f.otherDay(beat, now) ? null : f.ago(beat, now)),
      secondary: MsButton(
        label: s.wait(l.name),
        size: MsButtonSize.lg,
        variant: MsButtonVariant.ghost,
        icon: const MsIcon(MsIcons.clock),
        onPressed: () async {
          await app.setNotifyWhenFree(space.id, true);
          if (context.mounted) toast(context, s.willNotify, tone: MsToastTone.info);
        },
      ),
      primary: MsButton(
        label: s.forcePlay,
        variant: MsButtonVariant.danger,
        size: MsButtonSize.lg,
        icon: const MsIcon(MsIcons.unlock),
        onPressed: app.connection == Connection.online
            ? () => showForceDialog(context, space.id)
            : null,
      ),
    );
  }
}

/// Under the panel of a server that does not respond: what is on the hub
/// and what may be only on the PC of whoever was hosting.
class _WorldWhere extends StatelessWidget {
  const _WorldWhere({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final f = strings.fmt;
    final l = space.lock!;
    final head = space.head!;
    final saved = f.clockOn(app.localTime(head.ts), app.now());
    return MsPanel(
      title: s.worldWhere,
      child: MsStack(
        gap: 8,
        children: [
          MsFacts([
            MsFact(s.safeOnHub, s.safeValue(head.n, head.author, saved)),
            MsFact(s.maybeOnly(l.name), s.maybeValue(saved)),
          ]),
          MsText.small(s.staleAdvice(l.name, head.n), tone: MsTextTone.secondary),
        ],
      ),
    );
  }
}

class _MinePanel extends StatelessWidget {
  const _MinePanel({required this.space});
  final SpaceSummary space;

  @override
  Widget build(BuildContext context) {
    final s = context.s.server;
    return _PlayFrame(label: s.mineTitle, title: MsText.h3(s.mineTitle), text: s.mineText);
  }
}

/// Outcome of the last operation, until it is dismissed.
class _Outcome extends StatelessWidget {
  const _Outcome({required this.state});
  final SpaceState state;

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    final s = strings.server;
    final close = MsButton(
      label: strings.actions.close,
      variant: MsButtonVariant.ghost,
      size: MsButtonSize.sm,
      onPressed: state.clearOutcome,
    );
    final o = state.outcome!;
    return switch (o) {
      PullDone(:final result) => MsAlert(
        tone: MsAlertTone.ok,
        title: s.pulledTitle(result.n),
        text: [
          s.pulledText(result.written, result.deleted),
          if (result.backup != null) s.backupText(result.backup!),
        ].join(' '),
        actions: [close],
      ),
      PushDone(:final result) => MsAlert(
        tone: MsAlertTone.ok,
        title: result.generation == null ? s.nothingToPush : s.pushedTitle(result.generation!.n),
        text: result.kept.isEmpty ? null : s.keptText(result.kept.length, result.kept.first),
        actions: [close],
      ),
      VerifyDone(:final files, :final diff) =>
        diff.isEmpty
            ? MsAlert(
                tone: MsAlertTone.ok,
                title: s.verifyOkTitle,
                text: s.verifyOkText(files),
                actions: [close],
              )
            : MsAlert(
                tone: MsAlertTone.warn,
                title: s.verifyDiffTitle,
                text: s.verifyDiffText(diff.changed.length, diff.removed.length, diff.added.length),
                actions: [close],
              ),
      OpFailed(:final error)
          when error is SyncException && error.kind == SyncErrorKind.dirtyLocal =>
        MsAlert(
          tone: MsAlertTone.warn,
          title: s.dirtyTitle,
          text: s.dirtyText(
            diverged: error.diverged,
            changed: error.changed.length,
            removed: error.removed.length,
          ),
          actions: [
            close,
            if (error.diverged)
              MsButton(
                label: s.downloadAnyway,
                size: MsButtonSize.sm,
                onPressed: () => state.pull(discardLocal: true),
              )
            else
              MsButton(
                label: s.uploadMine,
                variant: MsButtonVariant.primary,
                size: MsButtonSize.sm,
                onPressed: state.push,
              ),
          ],
        ),
      OpFailed(:final op, :final error) => MsAlert(
        tone: MsAlertTone.err,
        title: s.failedTitle(SyncOpName.values[op.index]),
        text: errorText(strings, error),
        actions: [close],
      ),
    };
  }
}

/// Row of a version: number, title, author and when, counts.
class GenerationRow extends StatelessWidget {
  const GenerationRow({
    super.key,
    required this.gen,
    required this.isHead,
    this.when,
    this.selected = false,
    this.onTap,
  });

  final GenerationSummary gen;
  final bool isHead;

  /// When, already formatted (by default "N min ago").
  final String? when;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final st = gen.stats;
    // the number's colour tells the type: green save, blue automatic,
    // yellow restore (the title says it in words)
    final tone = switch (gen.kind) {
      GenerationKind.push => MsLevelTone.accent,
      GenerationKind.autosave => MsLevelTone.info,
      GenerationKind.restore => MsLevelTone.warn,
    };
    return MsListRow(
      // the title wraps as much as needed instead of shrinking to a few
      // letters beside «Current»
      selected: selected,
      onTap: onTap,
      // fixed column: numbers stay aligned even with #10 and beyond;
      // 72 so that "#9999" fits (at 56 "#140" became "#1...")
      lead: SizedBox(
        width: PixelScope.of(context).d(72),
        child: Align(
          alignment: Alignment.centerLeft,
          child: MsLevel('#${gen.n}', tone: tone),
        ),
      ),
      title: strings.versions.title(gen),
      // who (in their colour), when, how much and what changed: a single
      // row of labels that wraps, so the name stays on the first line
      metaChild: Wrap(
        spacing: PixelScope.of(context).d(4),
        runSpacing: PixelScope.of(context).d(4),
        children: [
          MsNameTag(gen.author),
          for (final m in [
            when ?? strings.fmt.ago(app.localTime(gen.ts), app.now()),
            strings.fmt.size(st.size),
            s.statsLabel(st.added, st.changed, st.removed),
          ])
            MsMeta([m]),
        ],
      ),
      trail: isHead ? MsPill(strings.versions.current, tone: MsStatusTone.ok) : null,
    );
  }
}

/// This server on this PC: local copy, folder, Java, memory and automatic
/// shutdown (preferences of this PC).
class _PcPanel extends StatelessWidget {
  const _PcPanel({required this.space, required this.state});
  final SpaceSummary space;
  final SpaceState state;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final t = strings.settings;
    final ss = state;
    final id = space.id;
    final mc = space.profile == Profile.minecraft;
    final head = space.headN;
    final base = ss.baseN;
    final pending = ss.pending;
    final java = ss.java;
    final prefs = ServerPrefs.fromPrefs(app.config.prefs, id);
    // without a choice on this PC the hub's one for the server applies
    // (read by _load, never during build)
    final hub = app.sessionSettings(id);
    final xmxGb = ((prefs.xmxMiB ?? 6144) / 1024).round().clamp(2, 16);
    final pill = !ss.linked
        ? null
        : pending != null
        ? MsPill(s.toDownload(pending.files), tone: MsStatusTone.warn)
        : ss.upToDate
        ? MsPill(s.upToDate, tone: MsStatusTone.ok)
        : null;
    final l = ss.layout;
    Widget change(String label, VoidCallback on) => MsButton(
      label: s.change,
      size: MsButtonSize.sm,
      semanticLabel: '${s.change} $label',
      onPressed: on,
    );
    return MsPanel(
      title: s.onPc,
      actions: [?pill],
      child: MsStack(
        gap: 12,
        children: [
          // rows like in the settings: icon, title with value and explanation
          // below, control on the right
          MsSettingList(
            children: [
              MsSettingRow(
                icon: const MsIcon(MsIcons.folder),
                tone: MsTextTone.info,
                title: s.folder,
                description: ss.linked
                    ? (base == null && head == 0
                          ? s.copyNever
                          : (base ?? 0) < head
                          ? s.copyBehind(base ?? 0, head)
                          : null)
                    : s.folderLater,
                // the path wraps instead of ending with dots
                value: MsText.mono(app.displayPath(ss.folder ?? ss.suggestedFolder), weight: 500),
                control: change(s.folder, () => showServerSettingsDialog(context, ss)),
              ),
              if (mc) ...[
                MsSettingRow(
                  icon: const MsIcon(MsIcons.java),
                  tone: MsTextTone.warn,
                  title: s.java,
                  description: prefs.javaPath == null ? t.javaAuto : null,
                  value: MsText(
                    java == null
                        ? (ss.javaLoading || ss.javas == null ? s.javaSearching : s.javaNone)
                        : s.javaOption(java.major),
                  ),
                  control: change(s.java, () => showJavaDialog(context, ss)),
                ),
                // a single row: the switch turns on the bar beside it
                // (which stays visible, off, at its value)
                MsSettingRow(
                  icon: const MsIcon(MsIcons.chart),
                  tone: MsTextTone.warn,
                  title: t.memoryMax,
                  description: t.memoryHint,
                  value: MsText(t.gb(xmxGb), tabular: true),
                  control: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: PixelScope.of(context).d(220),
                        child: MsSlider(
                          value: xmxGb.toDouble(),
                          min: 2,
                          max: 16,
                          step: 1,
                          semanticLabel: t.memoryMax,
                          semanticFormatter: (v) => t.gb(v.round()),
                          onChanged: prefs.xmxMiB == null
                              ? null
                              : (v) => app.setServerPref(id, 'xmx', v.round() * 1024),
                        ),
                      ),
                      SizedBox(width: PixelScope.of(context).d(16)),
                      MsSwitch(
                        value: prefs.xmxMiB != null,
                        semanticLabel: t.memorySet,
                        onChanged: (v) => app.setServerPref(id, 'xmx', v ? xmxGb * 1024 : null),
                      ),
                    ],
                  ),
                ),
                MsSettingRow(
                  icon: const MsIcon(MsIcons.stop),
                  tone: MsTextTone.warn,
                  title: t.autostop,
                  description: t.autostopHint(hub.autostopMinutes),
                  control: MsSwitch(
                    value: prefs.autostop ?? hub.autostop,
                    semanticLabel: t.autostop,
                    onChanged: (v) => app.setServerPref(id, 'autostop', v),
                  ),
                ),
              ],
            ],
          ),
          if (mc && l != null && !l.empty && l.launch == null)
            MsAlert(tone: MsAlertTone.warn, title: s.launchMissing),
          if (mc && ss.javaTooOld)
            MsAlert(
              tone: MsAlertTone.warn,
              title: s.javaOldTitle(java!.major),
              text: s.javaOldText(ss.requiredJava, ss.betterJava?.major),
              actions: [
                if (ss.betterJava != null)
                  MsButton(
                    label: s.useJava(ss.betterJava!.major),
                    size: MsButtonSize.sm,
                    onPressed: () => ss.useJava(ss.betterJava),
                  ),
              ],
            )
          else if (mc && ss.javas != null && java == null && ss.requiredJava > 0)
            MsAlert(
              tone: MsAlertTone.warn,
              title: s.javaNoneTitle(ss.requiredJava),
              text: s.javaNoneText(ss.requiredJava),
            ),
        ],
      ),
    );
  }
}

class _TransferPanel extends StatelessWidget {
  const _TransferPanel({required this.space, required this.state});
  final SpaceSummary space;
  final SpaceState state;

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    final s = strings.server;
    final f = strings.fmt;
    final t = state.transfer!;
    final op = SyncOpName.values[t.op.index];
    final frac = t.fraction;
    final eta = t.eta;
    return MsPanel(
      title: s.transfer,
      actions: [
        if (t.background) MsText.small(s.inBackground, tone: MsTextTone.secondary),
        MsButton(
          label: strings.actions.cancel,
          variant: MsButtonVariant.ghost,
          size: MsButtonSize.sm,
          onPressed: state.cancel,
        ),
      ],
      child: MsStack(
        gap: 12,
        children: [
          MsProgressMeta(
            start: RichLine([
              (s.transferTitle(t.phase, op, t.target), true),
              if (t.totalFiles > 0) (' (${s.filesOf(t.files, t.totalFiles)})', false),
            ], kind: MsTextKind.small),
            end: frac == null ? null : MsText.small(f.percent(frac), weight: 700, tabular: true),
          ),
          if (frac == null)
            MsProgress.indeterminate(semanticLabel: s.transferLabel(space.name))
          else
            MsProgress(value: frac, semanticLabel: s.transferLabel(space.name)),
          if (t.total > 0)
            MsProgressMeta(
              start: MsText.small(
                s.bytesOf(
                  f.size(t.done),
                  f.size(t.total),
                  t.bytesPerSecond == null ? null : f.speed(t.bytesPerSecond!),
                ),
                tabular: true,
              ),
              end: eta == null ? null : MsText.small(s.eta(f.timeLeft(eta)), tabular: true),
            ),
        ],
      ),
    );
  }
}
