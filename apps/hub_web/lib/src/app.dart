// The app: router, theme (light/dark/system) and language from the state,
// texts, popup notifications. Pages live inside the frame (shell/).
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_ui/ms_ui.dart';

import 'l10n/l10n.dart';
import 'router.dart';
import 'shell/feedback.dart';
import 'state/hub_state.dart';

class HubWebApp extends StatefulWidget {
  const HubWebApp({super.key, required this.state, this.router});

  final HubState state;

  /// Already built router (tests: initial path); by default its own.
  final GoRouter? router;

  @override
  State<HubWebApp> createState() => _HubWebAppState();
}

class _HubWebAppState extends State<HubWebApp> {
  final toasts = MsToastController();
  GoRouter? _own;
  GoRouter get router => widget.router ?? (_own ??= buildRouter());

  // the only parts of the state the root needs: everything else reaches the
  // pages through HubStateScope
  late var _look = _readLook();

  (Lang, ThemeChoice, String?) _readLook() =>
      (widget.state.lang, widget.state.themeChoice, widget.state.hub?.name);

  void _onState() {
    final now = _readLook();
    if (now != _look) setState(() => _look = now);
  }

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
  }

  @override
  void didUpdateWidget(HubWebApp old) {
    super.didUpdateWidget(old);
    if (old.state == widget.state) return;
    old.state.removeListener(_onState);
    widget.state.addListener(_onState);
    _look = _readLook();
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    toasts.dispose();
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (lang, _, hubName) = _look;
    final strings = WebStrings(lang);
    return HubStateScope(
      state: widget.state,
      child: WidgetsApp.router(
        routerConfig: router,
        title: hubName ?? 'MineSync',
        color: pratoDark.accent,
        debugShowCheckedModeBanner: false,
        builder: (context, child) {
          final theme = widget.state.themeFor(MediaQuery.platformBrightnessOf(context));
          return WebStringsScope(
            strings: strings,
            child: MsTheme(
              data: theme,
              child: ToastScope(
                controller: toasts,
                child: MsToastHost(
                  controller: toasts,
                  closeLabel: strings.actions.close,
                  child: child!,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
