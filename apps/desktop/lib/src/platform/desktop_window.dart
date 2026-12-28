// Real main window (window_manager): without the system frame, with the
// title bar drawn by the app, minimum size, position and size remembered in
// the preferences, close intercepted.
import 'dart:async';
import 'dart:io';
import 'dart:math' show max, min;
import 'dart:ui' show AppExitResponse;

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
/// It is then fitted into the screen that holds most of that strip: a window
/// saved on a large monitor, reopened on the laptop alone, would otherwise
/// keep a size larger than the screen, with its edges unreachable.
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
  Rect? home;
  var best = 0.0;
  for (final s in screens) {
    final i = s.intersect(grip);
    if (i.width < 120 || i.height < 20) continue;
    final area = i.width * i.height;
    if (area > best) (home, best) = (s, area);
  }
  return home == null ? null : fitInto(r, home);
}

/// Window at the first start, or when the saved one is on no screen: the
/// default size, shrunk to the primary screen (the one at the origin) if
/// that is smaller, and centered on it. 1280×800 does not fit a 1366×768
/// laptop once the taskbar is taken away: the window would open with its
/// title bar or its bottom edge out of reach. Null with no screens known.
Rect? firstStartBounds(List<Rect> screens) {
  if (screens.isEmpty) return null;
  final s = screens.firstWhere((s) => s.contains(Offset.zero), orElse: () => screens.first);
  final w = min(defaultWindowSize.width, s.width);
  final h = min(defaultWindowSize.height, s.height);
  return Rect.fromLTWH(s.left + (s.width - w) / 2, s.top + (s.height - h) / 2, w, h);
}

/// [r] moved and shrunk as little as needed to lie inside [screen]; never
/// below the minimum size, unless the screen itself is smaller.
Rect fitInto(Rect r, Rect screen) {
  double clamp(double v, double lo, double hi) => v < lo ? lo : (v > hi ? hi : v);
  final width = min(max(r.width, minWindowSize.width), screen.width);
  final height = min(max(r.height, minWindowSize.height), screen.height);
  return Rect.fromLTWH(
    clamp(r.left, screen.left, screen.right - width),
    clamp(r.top, screen.top, screen.bottom - height),
    width,
    height,
  );
}

/// [wanted] as the minimum size of a window at [window]: no larger than its
/// screen, or its edges could never be reached (200 % asks for 2048×1400). The
/// screen is the one with most of the window; with none known, [wanted].
Size reachableMinimum(Size wanted, Rect? window, List<Rect> screens) {
  if (screens.isEmpty) return wanted;
  double shared(Rect s) {
    final i = window == null ? Rect.zero : s.intersect(window);
    return i.width <= 0 || i.height <= 0 ? 0 : i.width * i.height;
  }

  final screen = screens.reduce((a, b) => shared(b) > shared(a) ? b : a);
  return Size(min(wanted.width, screen.width), min(wanted.height, screen.height));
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

  @visibleForTesting
  DesktopWindow.forTest() : _inTest = true;

  /// Initializes the plugin; throws if it is not available.
  static Future<DesktopWindow> create() async {
    await windowManager.ensureInitialized();
    final w = DesktopWindow._();
    windowManager.addListener(w);
    await windowManager.setPreventClose(true);
    // macOS: Cmd+Q, Quit in the Dock and logout do not close the window,
    // they ask the application to terminate (applicationShouldTerminate,
    // which Flutter turns into this request). Without an answer here the
    // app quit at once: no confirmation with a session running, no final
    // upload, the lock left to expire.
    if (Platform.isMacOS) {
      w._exitListener = AppLifecycleListener(onExitRequested: w.onExitRequested);
    }
    return w;
  }

  AppLifecycleListener? _exitListener;

  /// The system asks the app to terminate: it goes through the same path as
  /// closing the window, and the system's request is refused. Once that path
  /// has finished, [quitNow] terminates again (window_manager's destroy is
  /// NSApp.terminate on macOS), and then the answer is yes.
  @visibleForTesting
  Future<AppExitResponse> onExitRequested() async {
    if (_destroyed) return AppExitResponse.exit;
    unawaited(requestQuit());
    return AppExitResponse.cancel;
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
    final bounds = restorableBounds(saved, screens) ?? firstStartBounds(screens);
    _normal = bounds;
    final options = WindowOptions(
      size: bounds?.size ?? defaultWindowSize,
      minimumSize: reachableMinimum(minWindowSize, bounds, screens),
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
  Future<void> setMinimumSize(Size size) async {
    _wantedMin = size;
    await _applyMinimum();
  }

  /// The screens now, without the bars of the system.
  Future<List<Rect>> Function() screens = () async => const [];

  Size? _wantedMin;
  Size? _appliedMin;

  /// Again after a move: the window may be on another screen.
  Future<void> _applyMinimum() async {
    final wanted = _wantedMin;
    if (wanted == null) return;
    final size = reachableMinimum(wanted, await windowManager.getBounds(), await screens());
    if (size == _appliedMin || wanted != _wantedMin) return;
    _appliedMin = size;
    await windowManager.setMinimumSize(size);
  }

  @override
  set onCloseRequested(Future<bool> Function()? handler) => _onClose = handler;

  /// Close requested by the system (Alt+F4, Cmd+Q, dock menu) or by «Quit»
  /// in the system tray: if the handler says no (session in progress and
  /// the user cancels) nothing happens.
  ///
  /// One exit at a time: «Quit» in the system tray and Alt+F4 together
  /// would open two dialogs and release the instance twice.
  Future<void> requestQuit() async {
    if (_quitting || _destroyed) return;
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
    _exitListener?.dispose();
    if (Platform.isWindows && !_inTest) {
      // window_manager's destroy ends the process on Windows with
      // 0xC000041D (an exception in a window callback), after everything
      // above is saved: the launcher logged a crash at every quit (CI e2e).
      // Everything is closed by now: end the process with a clean code.
      exit(0);
    }
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  bool _inTest = false;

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
      if (!_destroyed) await _applyMinimum();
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
