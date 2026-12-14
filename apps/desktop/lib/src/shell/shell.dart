// App frame: app-drawn title bar, sidebar with the servers and the content
// of the current screen.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../dialogs/app_dialogs.dart';
import '../l10n/l10n.dart';
import '../platform/platform.dart';
import '../screens/common.dart' show ServerNavIcon, serverIconUrl;
import '../screens/screens.dart';
import '../state/app_state.dart';

/// Operating system for the title bar appearance.
MsTitlebarOs get hostTitlebarOs => Platform.isMacOS
    ? MsTitlebarOs.mac
    : Platform.isWindows
    ? MsTitlebarOs.windows
    : MsTitlebarOs.linux;

/// Scale for which the last minimum window size was set.
double? _minScale;

class Shell extends StatelessWidget {
  const Shell({super.key, required this.platform, this.os});

  final PlatformServices platform;

  /// Title bar appearance (the system one by default).
  final MsTitlebarOs? os;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.shell;
    final c = MsTheme.colorsOf(context);
    final route = app.route;
    // minimum window size in proportion to the interface size
    final scale = PixelScope.of(context).scale;
    if (scale != _minScale) {
      _minScale = scale;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(platform.window.setMinimumSize(minWindowDesignSize * scale)),
      );
    }
    final firstRun = route is FirstRunRoute;
    return ColoredBox(
      color: c.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MsTitlebar(
            os: os ?? hostTitlebarOs,
            title: s.appName,
            version: '0.1.7',
            logo: const MsLogo(size: 16),
            minimizeLabel: s.minimize,
            maximizeLabel: s.maximize,
            closeLabel: s.close,
            crumbs: _crumbs(context, route),
            end: [
              if (!firstRun) _UpdateChip(platform: platform),
              if (!firstRun) _UpdatePrompt(app: app, platform: platform),
              if (!firstRun) _ConnectionChip(app: app),
            ],
            onMinimize: platform.window.minimize,
            onMaximize: platform.window.toggleMaximize,
            onClose: platform.window.hide,
            dragArea: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) => platform.window.startDragging(),
              onDoubleTap: platform.window.toggleMaximize,
            ),
          ),
          Expanded(
            child: firstRun
                ? const FirstRunScreen()
                : CallbackShortcuts(
                    bindings: {
                      // new server (admin only), from every screen
                      const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
                        if (app.me?.admin ?? false) app.go(const NewServerRoute());
                      },
                    },
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const AppSidebar(),
                        Expanded(child: screenFor(route)),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  List<String> _crumbs(BuildContext context, AppRoute r) {
    final app = AppStateScope.of(context);
    final s = context.s.shell;
    String name(String id) => app.space(id)?.name ?? id;
    return switch (r) {
      FirstRunRoute() => const [],
      HomeRoute() => [s.home],
      ServerRoute(:final space) => [s.servers, name(space)],
      SessionRoute(:final space) => [s.servers, name(space)],
      HistoryRoute(:final space) => [s.servers, name(space)],
      ModpackRoute(:final space, :final client) => [
        s.servers,
        name(space),
        client ? context.s.modpack.viewClient : context.s.modpack.tab,
      ],
      NewServerRoute() => [s.servers, s.newServer],
      SettingsRoute() => [s.settings],
    };
  }
}

/// "Riavvia per vX" when an update is ready; the dialog never opens during a
/// session.
class _UpdateChip extends StatelessWidget {
  const _UpdateChip({required this.platform});
  final PlatformServices platform;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: platform.updates,
    builder: (context, _) {
      final v = platform.updates.ready;
      if (v == null) return const SizedBox.shrink();
      return MsChip(
        context.s.shell.restartFor(v),
        tone: MsChipTone.update,
        icon: const MsIcon(MsIcons.download),
        onTap: () async {
          if (await showUpdateReady(context, version: v)) await platform.updates.restart();
        },
      );
    },
  );
}

/// The centered dialog for a ready update: at startup (if the version was
/// not postponed) and after «Controlla ora» in the settings. «Più tardi»
/// leaves only the notification at the top and holds until an even newer
/// version comes out. Never during a session.
class _UpdatePrompt extends StatefulWidget {
  const _UpdatePrompt({required this.app, required this.platform});
  final AppState app;
  final PlatformServices platform;

  @override
  State<_UpdatePrompt> createState() => _UpdatePromptState();
}

class _UpdatePromptState extends State<_UpdatePrompt> {
  int _seen = 0;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_check);
    // the startup request can arrive before the shell exists
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    widget.app.removeListener(_check);
    super.dispose();
  }

  Future<void> _check() async {
    final app = widget.app;
    if (!mounted || _open || app.updatePromptSeq == _seen) return;
    _seen = app.updatePromptSeq;
    final explicit = app.updatePromptExplicit;
    final up = widget.platform.updates;
    // also a version still downloading: the dialog is the first thing seen
    // and becomes «Riavvia ora» when it is ready
    final v = up.ready ?? up.downloading;
    if (v == null || app.hosting || !app.shouldPromptUpdate(v, explicit: explicit)) return;
    _open = true;
    try {
      if (await showUpdateReady(context, version: v, updates: up)) {
        await widget.platform.updates.restart();
      } else {
        // the preference applies at once; the file is written later, without
        // keeping the dialog closed for the next «Controlla ora»
        unawaited(app.setPref('updateLater', v));
      }
    } finally {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _ConnectionChip extends StatelessWidget {
  const _ConnectionChip({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final s = context.s.shell;
    return switch (app.connection) {
      Connection.online => MsLive(s.connected(app.hub?.name ?? '', app.latencyMs ?? 0)),
      Connection.offline => MsLive(s.offline, online: false),
      Connection.connecting || Connection.none => MsLive(s.connecting, online: false),
    };
  }
}

/// Sidebar: Home, the hub's servers with the lock state, the settings.
class AppSidebar extends StatelessWidget {
  const AppSidebar({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final s = context.s.shell;
    final route = app.route;
    final g = PixelScope.of(context);
    return MsSidebar(
      children: [
        MsNavItem(
          label: s.home,
          icon: const MsIcon(MsIcons.home),
          current: route is HomeRoute,
          onPressed: () => app.go(const HomeRoute()),
        ),
        MsSidebarSection(s.servers),
        for (final sp in app.spaces)
          MsNavItem(
            label: sp.name,
            icon: ServerNavIcon(url: serverIconUrl(app, sp.id, sp.head?.n)),
            iconSize: 24,
            current: switch (route) {
              ServerRoute(:final space) ||
              SessionRoute(:final space) ||
              HistoryRoute(:final space) ||
              ModpackRoute(:final space) => space == sp.id,
              _ => false,
            },
            trailing: MsNavTrail(dot: _dot(sp.lock)),
            // the state not only by the dot's color
            semanticLabel:
                '${sp.name}, ${switch (_dot(sp.lock)) {
                  MsNavDotKind.free => context.s.server.lockFree,
                  MsNavDotKind.stale => context.s.server.lockStale,
                  _ => context.s.server.lockPlay,
                }}',
            onPressed: () => app.go(ServerRoute(sp.id)),
          ),
        if (app.spaces.isEmpty && app.connection == Connection.online)
          Padding(
            padding: EdgeInsets.fromLTRB(g.d(8), g.d(4), g.d(8), g.d(8)),
            child: MsText.small(context.s.home.noServers, tone: MsTextTone.secondary),
          ),
        // dashed slot aligned with the items (same column as the icon);
        // Ctrl+N works but is not shown
        if (app.me?.admin ?? false)
          MsNavItem(
            label: s.newServer,
            icon: const MsIcon(MsIcons.plus),
            dashed: true,
            current: route is NewServerRoute,
            semanticLabel: s.newServer,
            onPressed: () => app.go(const NewServerRoute()),
          ),
        const Spacer(),
        if (app.prefetching case final id?) _Prefetch(space: id),
      ],
      // Settings at the bottom, under a thin line: a utility item, not a place
      // like the servers
      footer: [
        MsNavItem(
          label: s.settings,
          icon: const MsIcon(MsIcons.gear),
          current: route is SettingsRoute,
          onPressed: () => app.go(const SettingsRoute()),
        ),
      ],
    );
  }

  static MsNavDotKind _dot(LockHolder? l) => l == null
      ? MsNavDotKind.free
      : l.stale
      ? MsNavDotKind.stale
      : MsNavDotKind.play;
}

/// Background prefetch at the bottom of the sidebar.
class _Prefetch extends StatelessWidget {
  const _Prefetch({required this.space});
  final String space;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.home;
    final ss = app.spaceState(space);
    return ListenableBuilder(
      listenable: ss,
      builder: (context, _) {
        final t = ss.transfer;
        // only while it is really downloading: in the initial scan and in the
        // closing after the last byte there is no fraction and the box used to
        // show 0% before disappearing; at 100% it disappears at once, like the
        // bar on the server page
        if (t == null || t.phase != 'download' || t.total <= 0 || t.done >= t.total) {
          return const SizedBox.shrink();
        }
        final frac = t.fraction ?? 0;
        final name = app.space(space)?.name ?? space;
        return MsSlot(
          padding: const EdgeInsets.all(12),
          child: MsStack(
            gap: 8,
            children: [
              MsText.label(strings.shell.background, tone: MsTextTone.secondary),
              MsProgressMeta(
                start: MsText.rich([
                  MsSpan('${s.prefetchWord} '),
                  MsSpan(name, strong: true),
                ], kind: MsTextKind.small),
                end: MsText.small(strings.fmt.percent(frac), weight: 700, tabular: true),
              ),
              MsProgress(
                value: frac,
                thin: true,
                semanticLabel: strings.shell.prefetching(name, (frac * 100).floor()),
              ),
              MsText.small(s.prefetchHint, tone: MsTextTone.secondary),
            ],
          ),
        );
      },
    );
  }
}
