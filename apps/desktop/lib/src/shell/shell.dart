// App frame: app-drawn title bar, sidebar with the servers and the content
// of the current screen.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show HubConnection, HubLink;

import '../l10n/l10n.dart';
import '../platform/platform.dart';
import '../screens/first_run.dart';
import '../screens/screens.dart';
import '../state/app_state.dart';
import 'sidebar.dart';
import 'update_prompt.dart';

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
    final g = PixelScope.of(context);
    final scale = g.scale;
    if (scale != _minScale) {
      _minScale = scale;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(platform.window.setMinimumSize(minWindowDesignSize * scale)),
      );
    }
    final firstRun = route is FirstRunRoute;
    return ColoredBox(
      color: c.surfaceContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MsTitlebar(
            os: os ?? hostTitlebarOs,
            title: s.appName,
            version: minesyncVersion,
            minimizeLabel: s.minimize,
            maximizeLabel: s.maximize,
            closeLabel: context.s.actions.close,
            end: [
              if (!firstRun) UpdateChip(platform: platform),
              if (!firstRun) UpdatePrompt(app: app, platform: platform),
              if (!firstRun) _Connection(app: app),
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
                        // the page is one step above the window around it
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: g.d(8), bottom: g.d(8)),
                            child: MsPane(page: true, child: screenFor(route)),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Connection extends StatelessWidget {
  const _Connection({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    // a long name never pushes the buttons of the window out
    constraints: BoxConstraints(maxWidth: PixelScope.of(context).d(280)),
    child: HubConnection(
      link: switch (app.connection) {
        Connection.online => HubLink.online,
        Connection.offline => HubLink.offline,
        Connection.connecting || Connection.none => HubLink.connecting,
      },
      hub: app.hub?.name,
      latencyMs: app.latencyMs,
    ),
  );
}
