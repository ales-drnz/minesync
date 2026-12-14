import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:minesync_launcher/update.dart' show exitSecondary;
import 'package:ms_core/ms_core.dart';
import 'package:ms_log/ms_log.dart';

import 'src/app.dart';
import 'src/platform/desktop_platform.dart';
import 'src/platform/desktop_window.dart';
import 'src/platform/diagnostics.dart';
import 'src/platform/single_instance.dart';
import 'src/state/app_state.dart';

/// Seconda istanza che non riesce a raggiungere la prima (appesa).
const exitPrimaryUnresponsive = 77;

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  // il log prima di tutto: anche un errore nell'avvio deve finire in un file
  final log = startAppLogging(env);
  final boot = Logger('boot');
  boot.info(
    'MineSync $appVersion (installata ${env['MINESYNC_VERSION'] ?? '-'}) su '
    '${Platform.operatingSystem} ${Platform.operatingSystemVersion}, pid $pid',
  );
  final dir = configDir(env);

  // Una sola istanza: la seconda chiede alla prima di mostrarsi ed esce.
  final InstanceRole role;
  try {
    role = await SingleInstance.acquire(dir);
  } on Object catch (e, st) {
    boot.shout('istanza singola non disponibile', e, st);
    log.close();
    exit(1);
  }
  if (role is SecondaryInstance) {
    if (role.signaled) {
      boot.info('già in esecuzione: chiesto all\'altra istanza di mostrarsi');
      log.close();
      exit(exitSecondary);
    }
    // la prima tiene il lock ma non risponde: resterebbe tutto silenzioso,
    // almeno il log dice cosa succede
    boot.severe(
      'MineSync è già in esecuzione ma non risponde (pid ${role.otherPid ?? '?'}): '
      'chiuderla da Gestione attività e riaprire',
    );
    stderr.writeln('MineSync è già in esecuzione ma non risponde');
    log.close();
    exit(exitPrimaryUnresponsive);
  }
  final primary = role as PrimaryInstance;
  final unclean = log.beginSession(version: appVersion);
  if (unclean != null) boot.warning('l\'esecuzione precedente non si è chiusa bene: $unclean');

  // Tra il lock e il primo frame un errore lascerebbe un processo senza
  // finestra che tiene il lock: ogni avvio dopo diventerebbe una seconda
  // istanza che non riesce a farsi sentire. Si registra e si esce.
  final DesktopPlatform desktop;
  final AppState state;
  try {
    desktop = await DesktopPlatform.create(env: env, args: args, instance: primary);
    state = AppState(AppDeps(configDir: dir, platform: desktop.services, env: env));
    await desktop.attach(state);
  } on Object catch (e, st) {
    boot.shout('avvio non riuscito', e, st);
    try {
      await primary.dispose();
    } on Object {
      // si esce comunque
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
  // con la finestra già su un errore qui si mostra, non chiude l'app
  try {
    await state.start();
  } on Object catch (e, st) {
    AppErrors.instance.report(e, st, logger: 'boot');
  }
}
