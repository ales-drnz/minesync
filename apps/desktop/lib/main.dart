import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:minesync_launcher/update.dart' show exitSecondary;
import 'package:ms_core/ms_core.dart';
import 'package:ms_log/ms_log.dart';
import 'package:ms_protocol/ms_protocol.dart';

import 'src/app.dart';
import 'src/platform/desktop_platform.dart';
import 'src/platform/desktop_window.dart';
import 'src/platform/diagnostics.dart';
import 'src/platform/single_instance.dart';
import 'src/state/app_state.dart';
import 'src/update/update_service.dart' show markStarted;

/// Second instance that cannot reach the first one (hung).
const exitPrimaryUnresponsive = 77;

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  // logging first: even a startup error must end up in a file
  final log = startAppLogging(env);
  final boot = Logger('boot');
  boot.info(
    'MineSync $minesyncVersion (installed ${env['MINESYNC_VERSION'] ?? '-'}) on '
    '${Platform.operatingSystem} ${Platform.operatingSystemVersion}, pid $pid',
  );
  try {
    await markStarted(env);
  } on Object catch (e) {
    boot.warning('launcher start marker not written: $e');
  }
  final dir = configDir(env);

  // Single instance: the second one asks the first to show itself and exits.
  final InstanceRole role;
  try {
    role = await SingleInstance.acquire(dir);
  } on Object catch (e, st) {
    boot.shout('single instance not available', e, st);
    log.close();
    exit(1);
  }
  if (role is SecondaryInstance) {
    if (role.signaled) {
      boot.info('already running: asked the other instance to show itself');
      log.close();
      exit(exitSecondary);
    }
    // the first holds the lock but does not answer: everything would stay
    // silent, at least the log says what is happening
    boot.severe(
      'MineSync is already running but not responding '
      '(pid ${role.otherPid ?? '?'}): close it from Task Manager and reopen',
    );
    stderr.writeln('MineSync is already running but not responding');
    log.close();
    exit(exitPrimaryUnresponsive);
  }
  final primary = role as PrimaryInstance;
  final unclean = log.beginSession(version: minesyncVersion);
  if (unclean != null) boot.warning('the previous run did not close cleanly: $unclean');

  // Between the lock and the first frame an error would leave a process with
  // no window holding the lock: every later start would become a second
  // instance that cannot make itself heard. It is logged and we exit.
  final DesktopPlatform desktop;
  final AppState state;
  try {
    desktop = await DesktopPlatform.create(env: env, args: args, instance: primary);
    state = AppState(AppDeps(configDir: dir, platform: desktop.services, env: env));
    await desktop.attach(state);
  } on Object catch (e, st) {
    boot.shout('startup failed', e, st);
    try {
      await primary.dispose();
    } on Object {
      // we exit anyway
    }
    log.close();
    exit(1);
  }
  runApp(
    resizableFrame(
      MinesyncApp(state: state, platform: desktop.services, env: env, uncleanExit: unclean),
    ),
  );
  unawaited(desktop.afterFirstFrame());
  // with the window already up, an error here is shown, it does not close the
  // app
  try {
    await state.start();
  } on Object catch (e, st) {
    AppErrors.instance.report(e, st, logger: 'boot');
  }
}
