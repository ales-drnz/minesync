// Real desktop notifications (local_notifier: libnotify on Linux, toasts on
// Windows, UserNotifications on macOS).
//
// Windows: toasts require a Start menu shortcut with the app's AUMID;
// local_notifier creates or fixes it under the name "MineSync". The shortcut
// created by the installer (which points to the launcher) has the same
// name, so it is only marked with the AUMID and keeps pointing to the
// launcher.
import 'package:local_notifier/local_notifier.dart';

import 'platform.dart';

final class DesktopNotifications implements NotificationService {
  DesktopNotifications._(this._log);

  /// Initializes the plugin; throws if it is not available.
  static Future<DesktopNotifications> create({void Function(String)? log}) async {
    await localNotifier.setup(appName: 'MineSync', shortcutPolicy: ShortcutPolicy.requireCreate);
    return DesktopNotifications._(log ?? (_) {});
  }

  final void Function(String) _log;

  @override
  Future<void> show({required String title, required String body}) async {
    try {
      await LocalNotification(title: title, body: body).show();
    } on Object catch (e) {
      // A lost notification must never break whoever sends it.
      _log('notification not shown: $e');
    }
  }
}
