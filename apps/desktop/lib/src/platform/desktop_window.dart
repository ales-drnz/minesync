// Real main window (window_manager): without the system frame, with the
// title bar drawn by the app, minimum size, position and size remembered in
// the preferences, close intercepted.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

import 'platform.dart';

/// Minimum window size at startup (scale 1); then
/// [DesktopWindow.setMinimumSize] updates it to match the interface size.
const minWindowSize = minWindowDesignSize;

/// Size at first start.
const defaultWindowSize = Size(1280, 800);

/// Rectangle saved in the preferences, if still sensible: it must lie at
/// least partly (a strip of the title bar) inside one of the current
/// screens, otherwise (monitor unplugged) it starts again from the center.
Rect? restorableBounds(Object? saved, List<Rect> screens) {
  if (saved is! Map) return null;
  double? n(String k) => switch (saved[k]) {
    final num v => v.toDouble(),
    _ => null,
  };
  final x = n('x'), y = n('y'), w = n('w'), h = n('h');
  if (x == null || y == null || w == null || h == null) return null;
  final r = Rect.fromLTWH(
    x,
    y,
    w < minWindowSize.width ? minWindowSize.width : w,
    h < minWindowSize.height ? minWindowSize.height : h,
  );
  if (screens.isEmpty) return r; // unknown screens: trust it
  final grip = Rect.fromLTWH(r.left, r.top, r.width, 40);
  final visible = screens.any((s) {
    final i = s.intersect(grip);
    return i.width >= 120 && i.height >= 20;
  });
  return visible ? r : null;
}

/// Preference to save for [bounds].
Map<String, Object?> boundsPref(Rect bounds, {required bool maximized}) => {
  'x': bounds.left.round(),
  'y': bounds.top.round(),
  'w': bounds.width.round(),
  'h': bounds.height.round(),
  'max': maximized,
};

final class DesktopWindow with WindowListener implements WindowService {
  DesktopWindow._();

  /// Initializes the plugin; throws if it is not available.
  static Future<DesktopWindow> create() async {
    await windowManager.ensureInitialized();
    final w = DesktopWindow._();
    windowManager.addListener(w);
    await windowManager.setPreventClose(true);
    return w;
  }

  Future<bool> Function()? _onClose;
  void Function(Map<String, Object?>)? _saveBounds;
  Timer? _saveTimer;
  Rect? _normal;

  /// Whether there is a system tray icon to reopen the window from:
  /// without one, "hide" minimizes (otherwise the app would vanish).
  bool Function() trayAvailable = () => false;

  /// Called when the close is confirmed, before destroying the window
  /// (the icon and the instance lock are closed).
  Future<void> Function()? beforeQuit;

  /// Saved size, position and state; shows the window unless [hidden]
  /// (start with the system: it stays in the system tray).
  Future<void> setup({
    required Object? saved,
    required List<Rect> screens,
    required void Function(Map<String, Object?>) save,
    required String title,
    bool hidden = false,
  }) async {
    _saveBounds = save;
    final bounds = restorableBounds(saved, screens);
    _normal = bounds;
    final options = WindowOptions(
      size: bounds?.size ?? defaultWindowSize,
      minimumSize: minWindowSize,
      center: bounds == null,
      title: title,
      titleBarStyle: TitleBarStyle.hidden,
      windowButtonVisibility: false,
    );
    await windowManager.waitUntilReadyToShow(options, () {});
    if (bounds != null) await windowManager.setBounds(bounds);
    if (saved is Map && saved['max'] == true) await windowManager.maximize();
    if (hidden && trayAvailable()) {
      await windowManager.hide();
    } else {
      await show();
    }
  }

  @override
  Future<void> minimize() => windowManager.minimize();

  @override
  Future<void> toggleMaximize() async {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  @override
  Future<bool> get isMaximized => windowManager.isMaximized();

  @override
  Future<void> hide() async {
    if (trayAvailable()) {
      await windowManager.hide();
    } else {
      await windowManager.minimize();
    }
  }

  @override
  Future<void> show() async {
    if (await windowManager.isMinimized()) await windowManager.restore();
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  Future<void> startDragging() => windowManager.startDragging();

  @override
  Future<void> setMinimumSize(Size size) => windowManager.setMinimumSize(size);

  @override
  set onCloseRequested(Future<bool> Function()? handler) => _onClose = handler;

  /// Close requested by the system (Alt+F4, Cmd+Q, dock menu) or by «Quit»
  /// in the system tray: if the handler says no (session in progress and
  /// the user cancels) nothing happens.
  ///
  /// One exit at a time: «Quit» in the system tray and Alt+F4 together
  /// would open two dialogs and release the instance twice.
  Future<void> requestQuit() async {
    if (_quitting) return;
    _quitting = true;
    try {
      final ok = await (_onClose?.call() ?? Future.value(true));
      if (!ok) return;
      await quitNow();
    } finally {
      _quitting = false;
    }
  }

  bool _quitting = false;
  bool _destroyed = false;

  @override
  Future<void> quitNow() async {
    if (_destroyed) return;
    _destroyed = true;
    await _flushBounds();
    try {
      await beforeQuit?.call();
    } on Object catch (e, st) {
      // the window closes anyway: an error in the cleanup must not leave a
      // process alive without a window
      onQuitError?.call(e, st);
    }
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  /// Error in the cleanup before exit (goes to the log).
  void Function(Object error, StackTrace stack)? onQuitError;

  @override
  void onWindowClose() => unawaited(requestQuit());

  @override
  void onWindowResized() => _scheduleSave();
  @override
  void onWindowMoved() => _scheduleSave();
  // On Linux only the "during" events arrive.
  @override
  void onWindowResize() => _scheduleSave();
  @override
  void onWindowMove() => _scheduleSave();
  @override
  void onWindowMaximize() => _scheduleSave();
  @override
  void onWindowUnmaximize() => _scheduleSave();

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () => unawaited(_flushBounds()));
  }

  Future<void> _flushBounds() async {
    _saveTimer?.cancel();
    final save = _saveBounds;
    if (save == null) return;
    try {
      if (await windowManager.isMinimized()) return;
      final max = await windowManager.isMaximized();
      // When maximized, the previous rectangle is saved, so that after
      // unmaximizing, the next start goes back to it.
      if (!max) _normal = await windowManager.getBounds();
      final r = _normal ?? await windowManager.getBounds();
      save(boundsPref(r, maximized: max));
    } on Object {
      // window already destroyed
    }
  }
}

/// On Linux, without the system frame, the app draws the resize borders;
/// elsewhere the native ones stay.
Widget resizableFrame(Widget child) {
  if (!Platform.isLinux) return child;
  return Directionality(
    textDirection: TextDirection.ltr,
    child: DragToResizeArea(resizeEdgeSize: 6, child: child),
  );
}
