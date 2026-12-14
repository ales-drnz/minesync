// L'app: tema e lingua dalle preferenze, testi, notifiche a comparsa e la
// cornice con la schermata corrente.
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

  /// Ambiente del processo (intestazione di «Copia dettagli»).
  final Map<String, String> env;

  /// L'esecuzione precedente non si è chiusa bene: lo si dice all'avvio.
  final UncleanExit? uncleanExit;

  /// Aspetto della barra del titolo (test e anteprime).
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
    // errori imprevisti: un dialogo con il riferimento e «Copia dettagli»
    _errors = AppErrors.instance.stream.listen((e) => unawaited(_showError(error: e)));
    final unclean = widget.uncleanExit;
    if (unclean != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_showError(unclean: unclean)));
    }
    // chiusura dal sistema o da "Esci" nella barra di sistema: con una
    // sessione in corso prima si ferma il server e si salva sull'hub
    widget.platform.window.onCloseRequested = () async {
      final ctx = _navigator.currentContext;
      if (ctx == null) return true;
      // finita in background si esce dalla stessa strada (icona, istanza,
      // posizione della finestra), non con exit()
      return confirmQuit(
        ctx,
        onFinishedInBackground: () => unawaited(widget.platform.window.quitNow()),
      );
    };
  }

  /// Un dialogo alla volta; mentre è aperto gli altri errori vanno solo nel log.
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

/// Accesso al controller delle notifiche a comparsa.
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
