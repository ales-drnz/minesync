// Log ed errori dell'app desktop: avvio del log (ms_log) prima di tutto il
// resto, cattura di ogni errore (Flutter, asincrono, isolate, debugPrint),
// intestazione di diagnostica, «Copia dettagli», cartella dei log e
// pacchetto .zip. Gli errori imprevisti arrivano all'interfaccia da
// [AppErrors], che li mostra in un dialogo con il riferimento da copiare.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:ms_log/ms_log.dart';

import '../state/session_state.dart' show appVersion;

/// Un errore da mostrare: riferimento (anche nel log), errore e stack.
final class ReportedError {
  const ReportedError(this.id, this.error, this.stack);
  final String id;
  final Object error;
  final StackTrace? stack;
}

/// Errori imprevisti per l'interfaccia. Lo stesso errore ripetuto (stesso
/// tipo e primo frame) va solo nel log: un dialogo ogni volta renderebbe
/// l'app inutilizzabile.
final class AppErrors {
  AppErrors._();
  static final instance = AppErrors._();

  final _ctrl = StreamController<ReportedError>.broadcast();
  final _seen = <String>{};
  DateTime? _lastShown;

  Stream<ReportedError> get stream => _ctrl.stream;

  /// Registra [error] nel log (sempre) e, se è nuovo, lo passa all'interfaccia.
  String report(Object error, StackTrace? stack, {String logger = 'uncaught'}) {
    final id = newErrorId();
    Logger(logger).severe('errore imprevisto [rif. $id]', error, stack);
    final key = '${error.runtimeType}|${_firstFrame(stack)}';
    final now = DateTime.now();
    final recent = _lastShown != null && now.difference(_lastShown!) < const Duration(seconds: 5);
    if (_seen.add(key) && !recent && _ctrl.hasListener) {
      _lastShown = now;
      _ctrl.add(ReportedError(id, error, stack));
    }
    return id;
  }

  static String _firstFrame(StackTrace? st) {
    if (st == null) return '';
    for (final l in st.toString().split('\n')) {
      if (l.trim().isNotEmpty) return l.trim();
    }
    return '';
  }
}

/// Avvia il log dell'app e aggancia la cattura degli errori. Da chiamare
/// come prima cosa in main(), dopo ensureInitialized.
LogSystem startAppLogging(Map<String, String> env) {
  final original = debugPrint;
  final sys = LogSystem.start(
    process: 'app',
    env: env,
    // in sviluppo le righe si vedono anche nella console di flutter run
    mirror: kReleaseMode ? null : (l) => original(l),
  );
  // le librerie e il codice vecchio che usano debugPrint finiscono nel log
  final printLog = Logger('print');
  debugPrint = (String? m, {int? wrapWidth}) {
    if (m != null) printLog.info(m);
  };
  FlutterError.onError = (d) {
    if (!kReleaseMode) FlutterError.presentError(d);
    if (d.silent) {
      Logger('flutter').warning(d.exceptionAsString(), d.exception, d.stack);
    } else {
      AppErrors.instance.report(d.exception, d.stack, logger: 'flutter');
    }
  };
  // errori asincroni non gestiti dell'isolate principale: niente crash
  PlatformDispatcher.instance.onError = (e, st) {
    AppErrors.instance.report(e, st);
    return true;
  };
  final port = RawReceivePort((Object? p) {
    if (p is List && p.length == 2) {
      Logger('isolate').severe('${p[0]}', null, StackTrace.fromString('${p[1]}'));
    }
  });
  Isolate.current.addErrorListener(port.sendPort);
  return sys;
}

/// Intestazione di «Copia dettagli» e del pacchetto.
Map<String, String> diagnosticsHeader({
  required Map<String, String> env,
  Map<String, String> extra = const {},
}) {
  final sys = LogSystem.current;
  final up = sys == null ? null : DateTime.now().difference(sys.startedAt);
  return {
    'MineSync':
        '$appVersion${env['MINESYNC_VERSION'] == null ? '' : ' (installata ${env['MINESYNC_VERSION']})'}',
    'sistema': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    'dart': Platform.version.split(' ').first,
    'lingua': Platform.localeName,
    'fuso': DateTime.now().timeZoneName,
    if (up != null) 'attiva da': '${up.inMinutes} min',
    if (sys != null) 'sessione': sys.session,
    ...extra,
  };
}

/// Testo per «Copia dettagli»: intestazione, errore e ultime righe dei log.
String copyableDetails({
  required Map<String, String> env,
  Map<String, String> extra = const {},
  String? title,
  ReportedError? error,
  int lines = 200,
}) {
  final sys = LogSystem.current;
  final dir = sys?.dir ?? logDir(env);
  return detailsText(
    header: diagnosticsHeader(env: env, extra: extra),
    title: title,
    errorId: error?.id,
    error: error?.error,
    stack: error?.stack,
    recent: readRecent(dir, max: lines),
    redactor: sys?.redactor ?? Redactor.fromEnv(env),
  );
}

/// Apre [path] nel file manager (Esplora file, Finder, quello del desktop).
Future<void> openFolder(String path) async {
  await Directory(path).create(recursive: true);
  final (cmd, args) = Platform.isWindows
      ? ('explorer', [path])
      : Platform.isMacOS
      ? ('open', [path])
      : ('xdg-open', [path]);
  try {
    await Process.start(cmd, args, mode: ProcessStartMode.detached);
  } on ProcessException catch (e) {
    Logger('diagnostics').warning('cartella non aperta: $path', e);
  }
}

/// Esporta il pacchetto di diagnostica nella cartella dei log (una sola
/// cartella da aprire e da cui prendere il file) e restituisce il percorso.
Future<String> exportDiagnostics({
  required Map<String, String> env,
  Map<String, String> extra = const {},
}) async {
  final sys = LogSystem.current;
  final dir = sys?.dir ?? logDir(env);
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final name =
      'minesync-diagnostica-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}.zip';
  final root = env['MINESYNC_ROOT'];
  final f = await exportBundle(
    dir: dir,
    header: diagnosticsHeader(env: env, extra: extra),
    out: joinPath(joinPath(dir, 'export'), name),
    extra: {
      // log del launcher, nella cartella dell'installazione
      if (root != null) ...{
        'installazione/launcher.log': joinPath(root, 'launcher.log'),
        'installazione/launcher.1.log': joinPath(root, 'launcher.log.1'),
        'installazione/state.json': joinPath(root, 'state.json'),
      },
    },
    redactor: sys?.redactor ?? Redactor.fromEnv(env),
  );
  Logger('diagnostics').info('pacchetto esportato: ${f.path}');
  return f.path;
}
