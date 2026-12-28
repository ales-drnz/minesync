// Real platform services for the desktop, with a fallback: if a plugin is
// missing or fails (system without a tray, missing library, tests) that
// service becomes the inert one and the app starts anyway.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:ms_log/ms_log.dart' show LogSystem, Logger;
import 'package:screen_retriever/screen_retriever.dart';

import '../state/app_state.dart';
import '../update/update_service.dart';
import 'autostart.dart';
import 'desktop_entry.dart';
import 'desktop_notifications.dart';
import 'desktop_tray.dart';
import 'desktop_window.dart';
import 'platform.dart';
import 'single_instance.dart';
import 'tray_status.dart';

/// First update check after startup, then at intervals.
const updateEvery = Duration(hours: 6);

final class DesktopPlatform {
  DesktopPlatform._({
    required this.services,
    required this.window,
    required this.tray,
    required this.instance,
    required this.env,
    required this.autostarted,
    required this.unavailable,
    required void Function(String) log,
  }) : _log = log;

  /// Creates the services. [window], [tray] and [notifications] build the
  /// real ones (replaceable in tests); if they throw, the inert one is used.
  static Future<DesktopPlatform> create({
    required Map<String, String> env,
    List<String> args = const [],
    PrimaryInstance? instance,
    void Function(String)? log,
    Future<DesktopWindow> Function()? window,
    Future<TrayService> Function(void Function() onOpen)? tray,
    Future<NotificationService> Function()? notifications,
  }) async {
    final platformLog = Logger('platform');
    final say = log ?? platformLog.info;
    final inert = PlatformServices.inert();
    final unavailable = <String>[];
    Future<T?> attempt<T>(String name, Future<T> Function() make) async {
      try {
        return await make();
      } on Object catch (e) {
        unavailable.add(name);
        say('$name unavailable, falling back: $e');
        return null;
      }
    }

    final w = await attempt('window', window ?? DesktopWindow.create);
    final WindowService win = w ?? inert.window;
    final t = await attempt(
      'tray',
      () => (tray ?? (open) => DesktopTray.create(onOpen: open))(() => unawaited(win.show())),
    );
    final n = await attempt(
      'notifications',
      notifications ?? () => DesktopNotifications.create(log: say),
    );
    final services = PlatformServices(
      window: win,
      tray: t ?? inert.tray,
      notifications: n ?? inert.notifications,
      autostart: SystemAutostart(command: launchCommand(env), env: env),
      updates: HubUpdateService(env: env, log: (s) => say('update: $s')),
    );
    // menu entry and icon in the taskbar (Linux)
    unawaited(installLinuxDesktopEntry(env, log: say));
    return DesktopPlatform._(
      services: services,
      window: w,
      tray: t,
      instance: instance,
      env: env,
      autostarted: args.contains(autostartArg) || env['MINESYNC_AUTOSTART'] == '1',
      unavailable: unavailable,
      log: say,
    );
  }

  final PlatformServices services;

  /// Real window, or null if window_manager is missing.
  final DesktopWindow? window;

  /// Real icon, or null if the system tray is missing.
  final TrayService? tray;
  final PrimaryInstance? instance;
  final Map<String, String> env;

  /// Started by the system at login: stays in the system tray.
  final bool autostarted;

  /// Services that fell back to the inert ones.
  final List<String> unavailable;
  final void Function(String) _log;

  TrayStatus? _trayStatus;
  StreamSubscription<void>? _showSub;
  Timer? _updateTimer;
  // the first update check waits for the hub: it is removed from
  // [AppState] as soon as it runs (or on shutdown)
  (AppState, VoidCallback)? _startupListener;
  (UpdateService, VoidCallback)? _foundListener;

  /// Connects the services to the state: window with the saved size, icon
  /// content, "show yourself" requests from other instances, periodic
  /// update check. To be called before runApp.
  Future<void> attach(AppState state) async {
    final w = window;
    if (w != null) {
      w
        ..trayAvailable = (() => tray != null)
        ..screens = _screens
        ..beforeQuit = dispose
        ..onQuitError = (e, st) => Logger('platform').severe('cleanup before exit', e, st);
      try {
        await w.setup(
          saved: state.config.prefs['window'],
          screens: await _screens(),
          save: (b) => unawaited(state.setPref('window', b)),
          title: 'MineSync',
        );
      } on Object catch (e) {
        _log('window setup failed: $e');
      }
    }
    _trayStatus = TrayStatus(
      state,
      services.tray,
      onOpen: () => unawaited(services.window.show()),
      onQuit: () => unawaited(quit()),
    );
    _showSub = instance?.showRequests.listen((_) => unawaited(services.window.show()));
    final updates = services.updates;
    if (updates is HubUpdateService) updates.beforeRestart = dispose;
    if (updates is HubUpdateService && updates.managed) {
      void tick() {
        final hub = state.config.hub;
        if (hub != null && state.connection == Connection.online) {
          unawaited(updates.check(Uri.parse(hub)));
        }
      }

      // at startup it checks as soon as the hub is there, then every
      // [updateEvery]; the first check asks for the centered dialog (if the
      // version was not postponed)
      void startup() {
        final hub = state.config.hub;
        if (hub == null || state.connection != Connection.online) return;
        state.removeListener(startup);
        _startupListener = null;
        unawaited(
          updates
              .check(Uri.parse(hub))
              .then((_) => state.requestUpdatePrompt(explicit: false), onError: (Object _) {}),
        );
      }

      _startupListener = (state, startup);
      state.addListener(startup);
      // already downloaded in a previous run: the dialog shows up at once,
      // without waiting for the hub
      unawaited(
        updates.loadStaged().then((_) {
          if (updates.ready != null) state.requestUpdatePrompt(explicit: false);
        }),
      );
      // new version just found on the hub: the dialog opens during the
      // download (with progress) instead of at the end
      String? announced;
      void found() {
        final v = updates.downloading;
        if (v == null || v == announced) return;
        announced = v;
        state.requestUpdatePrompt(explicit: false);
      }

      updates.addListener(found);
      _foundListener = (updates, found);
      startup();
      _updateTimer = Timer.periodic(updateEvery, (_) => tick());
    }
  }

  /// After the first frame: "started fine" marker for the launcher and, if
  /// started by the system, window in the system tray. While a new version
  /// is on trial the window stays visible.
  Future<void> afterFirstFrame() async {
    await WidgetsBinding.instance.endOfFrame;
    try {
      await markHealthy(env);
    } on Object catch (e) {
      _log('startup marker not written: $e');
    }
    if (autostarted && tray != null && env['MINESYNC_TRIAL'] != '1') {
      await services.window.hide();
    }
  }

  /// Exits after asking for confirmation (same path as closing from the
  /// system); without a real window it just exits.
  Future<void> quit() async {
    final w = window;
    if (w != null) return w.requestQuit();
    await dispose();
    exit(0);
  }

  Future<void> dispose() async {
    _updateTimer?.cancel();
    if (_startupListener case (final st, final l)) st.removeListener(l);
    _startupListener = null;
    if (_foundListener case (final u, final l)) u.removeListener(l);
    _foundListener = null;
    _trayStatus?.dispose();
    await _showSub?.cancel();
    try {
      await tray?.dispose();
    } on Object {
      // icon already gone
    }
    await instance?.dispose();
    Logger('platform').info('exit');
    // clean exit: the next start does not report an unexpected shutdown
    LogSystem.current?.close();
  }

  static Future<List<Rect>> _screens() async {
    try {
      return [
        for (final d in await screenRetriever.getAllDisplays())
          (d.visiblePosition ?? Offset.zero) & (d.visibleSize ?? d.size),
      ];
    } on Object {
      return const [];
    }
  }
}
