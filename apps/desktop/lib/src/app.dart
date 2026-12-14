// The app: theme and language from the preferences, texts, toast
// notifications and the frame with the current screen.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_log/ms_log.dart' show LogSystem, UncleanExit, logDir;
import 'package:ms_ui/ms_ui.dart';

import 'dialogs/app_dialogs.dart';
import 'l10n/l10n.dart';
import 'platform/diagnostics.dart';
import 'platform/platform.dart';
import 'shell/shell.dart';
import 'state/app_state.dart';

class MinesyncApp extends StatefulWidget {
  const MinesyncApp({
    super.key,
    required this.state,
    required this.platform,
    this.os,
    this.env = const {},
    this.uncleanExit,
  });

  final AppState state;
  final PlatformServices platform;

  /// Process environment (header of «Copia dettagli»).
  final Map<String, String> env;

  /// The previous run did not close cleanly: this is reported at startup.
  final UncleanExit? uncleanExit;

  /// Title bar appearance (tests and previews).
  final MsTitlebarOs? os;

  @override
  State<MinesyncApp> createState() => _MinesyncAppState();
}

class _MinesyncAppState extends State<MinesyncApp> {
  final toasts = MsToastController();
  final _navigator = GlobalKey<NavigatorState>();
  StreamSubscription<ReportedError>? _errors;
  bool _errorOpen = false;

  @override
  void initState() {
    super.initState();
    // unexpected errors: a dialog with the reference and «Copia dettagli»
    _errors = AppErrors.instance.stream.listen((e) => unawaited(_showError(error: e)));
    final unclean = widget.uncleanExit;
    if (unclean != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_showError(unclean: unclean)));
    }
    // close from the system or from "Esci" in the system tray: with a session
    // running, the server is stopped first and the world saved to the hub
    widget.platform.window.onCloseRequested = () async {
      final ctx = _navigator.currentContext;
      if (ctx == null) return true;
      // when it finishes in the background we exit the same way (icon,
      // instance, window position), not with exit()
      return confirmQuit(
        ctx,
        onFinishedInBackground: () => unawaited(widget.platform.window.quitNow()),
      );
    };
  }

  /// One dialog at a time; while it is open other errors go only to the log.
  Future<void> _showError({ReportedError? error, UncleanExit? unclean}) async {
    final ctx = _navigator.currentContext;
    if (ctx == null || _errorOpen) return;
    _errorOpen = true;
    final s = widget.state;
    final extra = {
      'hub': s.config.hub ?? '-',
      'connessione': s.connection.name,
      if (s.session != null) 'sessione di gioco': '${s.session!.space} ${s.session!.phase.name}',
      if (unclean != null) 'chiusura non pulita': '$unclean',
    };
    try {
      await showMsDialog<void>(
        context: ctx,
        builder: (dctx) => ErrorReportDialog(
          reference: error?.id,
          unclean: unclean != null,
          version: unclean?.version,
          details: () => copyableDetails(
            env: widget.env,
            extra: extra,
            title: unclean != null ? 'Chiusura non pulita' : 'Errore imprevisto',
            error: error,
          ),
          onOpenLogs: () => unawaited(openFolder(LogSystem.current?.dir ?? logDir(widget.env))),
          onClose: () => Navigator.of(dctx).pop(),
        ),
      );
    } finally {
      _errorOpen = false;
    }
  }

  @override
  void dispose() {
    unawaited(_errors?.cancel());
    widget.platform.window.onCloseRequested = null;
    toasts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppStateScope(
    state: widget.state,
    child: ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final theme = widget.state.theme;
        final strings = AppStrings(widget.state.lang);
        return WidgetsApp(
          navigatorKey: _navigator,
          title: 'MineSync',
          color: theme.colors.accent,
          debugShowCheckedModeBanner: false,
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            transitionDuration: Duration.zero,
            pageBuilder: (context, _, _) => builder(context),
          ),
          builder: (context, child) => AppStringsScope(
            strings: strings,
            child: MsTheme(
              data: theme,
              child: ToastScope(
                controller: toasts,
                child: MsToastHost(
                  controller: toasts,
                  closeLabel: strings.shell.close,
                  child: child!,
                ),
              ),
            ),
          ),
          home: Shell(platform: widget.platform, os: widget.os),
        );
      },
    ),
  );
}

/// Access to the toast notifications controller.
class ToastScope extends InheritedWidget {
  const ToastScope({super.key, required this.controller, required super.child});
  final MsToastController controller;

  static MsToastController of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ToastScope>()!.controller;

  static MsToastController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ToastScope>()?.controller;

  @override
  bool updateShouldNotify(ToastScope old) => old.controller != controller;
}
