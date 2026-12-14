// Integration with the operating system, behind interfaces: window, system
// tray icon, notifications, start with the system, single instance, update.
// The real implementations live in platform/ and are chosen in main.dart;
// tests use the fake ones below.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Size;

/// Minimum window size in design px: below it no fallback layouts are
/// needed. In logical px, multiply by the interface scale.
const minWindowDesignSize = Size(1024, 700);

/// The main window (title bar drawn by the app).
abstract interface class WindowService {
  Future<void> minimize();
  Future<void> toggleMaximize();
  Future<bool> get isMaximized;

  /// Hides the window (the system tray icon stays).
  Future<void> hide();
  Future<void> show();

  /// Starts moving the window by dragging the title bar.
  Future<void> startDragging();

  /// Minimum window size, in logical px: follows the interface size chosen
  /// in the settings.
  Future<void> setMinimumSize(Size size);

  /// Called when the user closes the window; if it returns false the close
  /// is cancelled (e.g. session in progress: it asks first).
  set onCloseRequested(Future<bool> Function()? handler);

  /// Exits without asking (the session already ended in the background):
  /// saves the position, releases icon and instance like a normal close.
  Future<void> quitNow();
}

/// System tray icon. In the menu, an action with an empty label is a
/// separator.
abstract interface class TrayService {
  Future<void> setStatus({required String tooltip, required List<TrayAction> actions});
  Future<void> dispose();
}

final class TrayAction {
  const TrayAction(this.label, this.onSelected, {this.enabled = true});
  final String label;
  final void Function() onSelected;
  final bool enabled;
}

/// Desktop notifications.
abstract interface class NotificationService {
  Future<void> show({required String title, required String body});
}

/// Start with the system.
abstract interface class AutostartService {
  Future<bool> get enabled;
  Future<void> setEnabled(bool on);
}

/// App update. Notifies the listeners when [ready] changes (for the
/// "Riavvia per vX" chip in the title bar).
abstract interface class UpdateService implements Listenable {
  /// Version ready for the restart, or null.
  String? get ready;

  /// New version found on the hub and being downloaded, or null.
  String? get downloading;

  /// Progress of [downloading], from 0 to 1 (null if not known yet).
  double? get progress;

  /// Version already downloaded in a previous run: reads it from disk
  /// without the hub, so the startup dialog can show up at once.
  Future<void> loadStaged();

  /// Checks for and downloads an update from the hub in the background.
  Future<void> check(Uri hub);

  /// Restarts into the new version (never during a session).
  Future<void> restart();
}

/// The set of platform services.
final class PlatformServices {
  const PlatformServices({
    required this.window,
    required this.tray,
    required this.notifications,
    required this.autostart,
    required this.updates,
  });

  /// Implementations that do nothing (tests, unsupported platforms).
  factory PlatformServices.inert() => PlatformServices(
    window: _InertWindow(),
    tray: _InertTray(),
    notifications: InertNotifications(),
    autostart: _InertAutostart(),
    updates: _InertUpdates(),
  );

  final WindowService window;
  final TrayService tray;
  final NotificationService notifications;
  final AutostartService autostart;
  final UpdateService updates;
}

final class _InertWindow implements WindowService {
  var _max = false;
  @override
  Future<void> minimize() async {}
  @override
  Future<void> toggleMaximize() async => _max = !_max;
  @override
  Future<bool> get isMaximized async => _max;
  @override
  Future<void> hide() async {}
  @override
  Future<void> show() async {}
  @override
  Future<void> startDragging() async {}
  @override
  Future<void> setMinimumSize(Size size) async {}
  @override
  set onCloseRequested(Future<bool> Function()? handler) {}
  @override
  Future<void> quitNow() async {}
}

final class _InertTray implements TrayService {
  @override
  Future<void> setStatus({required String tooltip, required List<TrayAction> actions}) async {}
  @override
  Future<void> dispose() async {}
}

/// Fake notifications: remembers them (for tests).
final class InertNotifications implements NotificationService {
  final shown = <(String, String)>[];
  @override
  Future<void> show({required String title, required String body}) async =>
      shown.add((title, body));
}

final class _InertAutostart implements AutostartService {
  var _on = false;
  @override
  Future<bool> get enabled async => _on;
  @override
  Future<void> setEnabled(bool on) async => _on = on;
}

final class _InertUpdates extends ChangeNotifier implements UpdateService {
  @override
  String? get ready => null;
  @override
  String? get downloading => null;
  @override
  double? get progress => null;
  @override
  Future<void> loadStaged() async {}
  @override
  Future<void> check(Uri hub) async {}
  @override
  Future<void> restart() async {}
}
