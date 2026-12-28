// Content of the system tray icon, derived from the app state: tooltip with
// the hub state, «Open MineSync», the state of each server (read-only),
// «Quit».
import 'package:flutter/foundation.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';
import 'platform.dart';

/// Tooltip and actions for the current state.
(String, List<TrayAction>) trayContent(
  AppState app, {
  required void Function() onOpen,
  required void Function() onQuit,
}) {
  final s = ShellStrings.of(app.lang);
  final lock = LockStrings.of(app.lang);
  final link = LinkStrings.of(app.lang);
  final hub = switch (app.connection) {
    Connection.online => link.online(app.hub?.name, app.latencyMs),
    Connection.offline => link.offline,
    Connection.connecting || Connection.none => link.connecting,
  };
  final tooltip = app.config.hub == null ? s.appName : '${s.appName}: $hub';
  final online = app.connection == Connection.online;
  return (
    tooltip,
    [
      TrayAction(s.trayOpen, onOpen),
      if (app.config.hub != null) ...[
        const TrayAction('', _none),
        TrayAction(hub, _none, enabled: false),
        if (online)
          for (final sp in app.spaces)
            TrayAction(
              '${sp.name}: ${switch (sp.lock) {
                null => lock.free.toLowerCase(),
                final l when l.stale => lock.stale.toLowerCase(),
                final l when l.info.action == 'push' => '${l.name}, ${lock.uploading.toLowerCase()}',
                final l => l.name,
              }}',
              _none,
              enabled: false,
            ),
      ],
      const TrayAction('', _none),
      TrayAction(s.trayQuit, onQuit),
    ],
  );
}

void _none() {}

/// Keeps the icon up to date as long as it lives.
final class TrayStatus {
  TrayStatus(this.app, this.tray, {required this.onOpen, required this.onQuit}) {
    app.addListener(_update);
    _update();
  }

  final AppState app;
  final TrayService tray;
  final void Function() onOpen;
  final void Function() onQuit;

  void _update() {
    final (tooltip, actions) = trayContent(app, onOpen: onOpen, onQuit: onQuit);
    tray.setStatus(tooltip: tooltip, actions: actions).catchError((Object e) {
      debugPrint('[tray] $e');
    });
  }

  void dispose() => app.removeListener(_update);
}
