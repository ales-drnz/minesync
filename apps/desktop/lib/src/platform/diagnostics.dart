// Logs and errors of the desktop app: log startup (ms_log) before anything
// else, capture of every error (Flutter, async, isolate, debugPrint),
// diagnostics header, «Copia dettagli», logs folder and .zip bundle.
// Unexpected errors reach the interface from [AppErrors], which shows them
// in a dialog with the reference to copy.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:ms_log/ms_log.dart';

import '../state/session_state.dart' show appVersion;

/// An error to show: reference (also in the log), error and stack.
final class ReportedError {
  const ReportedError(this.id, this.error, this.stack);
  final String id;
  final Object error;
  final StackTrace? stack;
}

/// Unexpected errors for the interface. The same error repeated (same type
/// and first frame) goes only to the log: a dialog every time would make the
/// app unusable.
final class AppErrors {
  AppErrors._();
  static final instance = AppErrors._();

  final _ctrl = StreamController<ReportedError>.broadcast();
  final _seen = <String>{};
  DateTime? _lastShown;

  Stream<ReportedError> get stream => _ctrl.stream;

  /// Records [error] in the log (always) and, if it is new, passes it to the
  /// interface.
  String report(Object error, StackTrace? stack, {String logger = 'uncaught'}) {
    final id = newErrorId();
    Logger(logger).severe('unexpected error [ref. $id]', error, stack);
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

/// Starts the app log and hooks up error capture. To be called as the first
/// thing in main(), after ensureInitialized.
LogSystem startAppLogging(Map<String, String> env) {
  final original = debugPrint;
  final sys = LogSystem.start(
    process: 'app',
    env: env,
    // in development the lines also show in the flutter run console
    mirror: kReleaseMode ? null : (l) => original(l),
  );
  // libraries and old code that use debugPrint end up in the log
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
  // unhandled async errors of the main isolate: no crash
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

/// Header of «Copia dettagli» and of the bundle.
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

/// Text for «Copia dettagli»: header, error and last lines of the logs.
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

/// Opens [path] in the file manager (Explorer, Finder, the desktop's one).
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
    Logger('diagnostics').warning('folder not opened: $path', e);
  }
}

/// Exports the diagnostics bundle to the logs folder (a single folder to
/// open and to take the file from) and returns the path.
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
      // launcher logs, in the installation folder
      if (root != null) ...{
        'installazione/launcher.log': joinPath(root, 'launcher.log'),
        'installazione/launcher.1.log': joinPath(root, 'launcher.log.1'),
        'installazione/state.json': joinPath(root, 'state.json'),
      },
    },
    redactor: sys?.redactor ?? Redactor.fromEnv(env),
  );
  Logger('diagnostics').info('bundle exported: ${f.path}');
  return f.path;
}
