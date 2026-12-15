// Real system tray icon (tray_manager). Left click: opens the window; right
// click: the menu (on Linux, with AppIndicator, every click opens the menu).
import 'dart:async';
import 'dart:io';

import 'package:tray_manager/tray_manager.dart';

import 'platform.dart';
import 'tray_check.dart';

final class DesktopTray with TrayListener implements TrayService {
  DesktopTray._(this._onOpen);

  /// Creates the icon; throws if the plugin or the system tray is missing,
  /// or if the icon did not really appear (see tray_check.dart).
  static Future<DesktopTray> create({required void Function() onOpen, TrayProbes? probes}) async {
    final t = DesktopTray._(onOpen);
    final icon = Platform.isWindows ? 'assets/tray/tray.ico' : 'assets/tray/tray.png';
    try {
      await checkTray(
        probes ?? TrayProbes.forPlatform(icon),
        () => trayManager.setIcon(icon),
        // at login the taskbar may come a few seconds after the app
        areaWait: Platform.isWindows ? const Duration(seconds: 10) : Duration.zero,
      );
    } on Object {
      try {
        await trayManager.destroy();
      } on Object {
        // no plugin, or nothing to remove
      }
      rethrow;
    }
    trayManager.addListener(t);
    return t;
  }

  final void Function() _onOpen;
  String? _last;

  @override
  Future<void> setStatus({required String tooltip, required List<TrayAction> actions}) async {
    // The menu is rebuilt only if it changed (the hub state changes often,
    // the menu rarely).
    final key = [tooltip, for (final a in actions) '${a.label}|${a.enabled}'].join('\n');
    if (key == _last) return;
    _last = key;
    final menu = Menu(
      items: [
        for (final a in actions)
          if (a.label.isEmpty)
            MenuItem.separator()
          else
            MenuItem(label: a.label, disabled: !a.enabled, onClick: (_) => a.onSelected()),
      ],
    );
    await trayManager.setContextMenu(menu);
    // On Linux AppIndicator has no tooltip.
    if (!Platform.isLinux) await trayManager.setToolTip(tooltip);
  }

  @override
  void onTrayIconMouseDown() => _onOpen();

  @override
  void onTrayIconRightMouseDown() => unawaited(trayManager.popUpContextMenu());

  @override
  Future<void> dispose() async {
    trayManager.removeListener(this);
    await trayManager.destroy();
  }
}
