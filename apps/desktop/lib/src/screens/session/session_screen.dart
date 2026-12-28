// Game session: serious notices, state and phases, how friends join, players,
// facts, console with filters, search and commands. Opens by itself the
// dialogs the session asks for (EULA, conflict, crash, outcome, start
// errors).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../dialogs/conflict_dialog.dart';
import '../../dialogs/crash_dialog.dart';
import '../../dialogs/eula_dialog.dart';
import '../../dialogs/session_ended_dialog.dart';
import '../../dialogs/start_error_dialog.dart';
import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import '../server/server_screen.dart';
import '../server/server_tabs.dart';
import 'session_alerts.dart';
import 'session_console.dart';
import 'session_panels.dart';
import 'session_status.dart';

class SessionScreen extends StatefulWidget {
  const SessionScreen({super.key, required this.space});

  /// Id of the space.
  final String space;

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen> {
  SessionController? _bound;
  StreamSubscription<SessionSignal>? _signals;
  bool _promptOpen = false;
  bool _conflictOpen = false;

  /// Last crash for the open dialog (only one, which updates).
  final _crash = ValueNotifier<CrashInfo?>(null);
  bool _crashOpen = false;
  Object? _errorShown;

  /// The console keeps its state when the layout changes.
  final _consoleKey = GlobalKey();
  final _searchFocus = FocusNode(debugLabel: 'console search');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = AppStateScope.of(context);
    final s = app.session;
    _bind(s != null && s.space == widget.space ? s : null);
  }

  void _bind(SessionController? s) {
    if (s == _bound) return;
    _bound?.removeListener(_onSession);
    unawaited(_signals?.cancel());
    _bound = s;
    _promptOpen = false;
    _conflictOpen = false;
    _errorShown = null;
    if (s != null) {
      s.addListener(_onSession);
      _signals = s.signals.listen(_onSignal);
      _onSession();
    }
  }

  @override
  void dispose() {
    _bound?.removeListener(_onSession);
    unawaited(_signals?.cancel());
    _searchFocus.dispose();
    _crash.dispose();
    super.dispose();
  }

  // --- dialogs asked for by the session ---------------------------------------------

  void _onSession() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openDialogs());
    });
  }

  Future<void> _openDialogs() async {
    final s = _bound;
    if (s == null) return;
    if (s.prompt == SessionPrompt.eula && !_promptOpen) {
      _promptOpen = true;
      final ok = await showEulaDialog(context, server: s.name);
      _promptOpen = false;
      s.answerPrompt(ok);
      return;
    }
    if (s.phase == SessionPhase.conflict && s.conflict != null && !_conflictOpen) {
      _conflictOpen = true;
      final app = AppStateScope.read(context);
      final head = app.space(s.space)?.head;
      final choice = await showConflictDialog(
        context,
        ConflictFacts.of(
          s,
          lastAuthor: head == null ? null : '${head.author}, ${context.s.fmt.clock(_ts(head.ts))}',
        ),
      );
      _conflictOpen = false;
      await s.resolveConflict(choice);
      return;
    }
    final e = s.error;
    if (s.phase == SessionPhase.failed &&
        e != null &&
        s.runningSince == null &&
        s.alerts.isEmpty &&
        !identical(e, _errorShown)) {
      _errorShown = e;
      final app = AppStateScope.read(context);
      // someone else pressed Play a moment earlier: not an error, we go
      // back to the server with who is playing, its address and "Notify me
      // when free"
      if (e is ApiError && e.code == ErrorCode.locked) {
        final l = e.details['lock'];
        final who = (l is Map<String, Object?> ? l['name'] as String? : null) ?? '?';
        final t = context.s.session;
        toast(context, t.startedFirstTitle(who), detail: t.startedFirstText);
        app.closeSession();
        unawaited(app.refreshSpaces().catchError((Object _) {}));
        app.go(ServerRoute(widget.space));
        return;
      }
      final a = await showStartError(context, server: s.name, error: e, freed: s.lockReleased);
      switch (a) {
        case StartErrorAction.retry:
          await _playAgain(app);
        case StartErrorAction.server:
          // the server's settings (Java, memory) are on its page
          app.closeSession();
          app.go(ServerRoute(widget.space));
        case StartErrorAction.close:
          break;
      }
    }
  }

  Future<void> _onSignal(SessionSignal sig) async {
    final s = _bound;
    if (s == null || !mounted) return;
    final t = context.s.session;
    switch (sig) {
      case SignalCrashed(:final crash):
        _crash.value = crash;
        // already open: shows the new crash by itself, no stacked dialogs
        if (_crashOpen) return;
        _crashOpen = true;
        final a = await showCrashDialog(context, server: s.name, crash: crash, latest: _crash);
        _crashOpen = false;
        if (a == CrashAction.dontRestart && s.active) await s.stop();
        final console = _consoleKey.currentContext;
        if (a == CrashAction.console && console != null && console.mounted) {
          await Scrollable.ensureVisible(console);
        }
      case SignalHubBack():
        ToastScope.of(context).show(MsToastData(t.hubBackTitle, detail: t.hubBackText));
      // not over another dialog (MineSync that closes): the page says it too
      case SignalEnded(:final ok)
          when ok && s.alerts.isEmpty && (ModalRoute.of(context)?.isCurrent ?? true):
        final app = AppStateScope.read(context);
        final again = await showSessionEnded(context, s);
        if (again) {
          await _playAgain(app);
        }
      default:
        break;
    }
  }

  Future<void> _playAgain(AppState app) async {
    app.closeSession();
    try {
      await app.play(widget.space);
    } on StateError {
      app.go(ServerRoute(widget.space));
    }
  }

  static DateTime _ts(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

  // --- build ------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final s = _bound;
    // the session was closed: back to the overview
    if (s == null) return ServerScreen(space: widget.space);
    return ListenableBuilder(listenable: s, builder: (context, _) => _page(context, s));
  }

  Widget _page(BuildContext context, SessionController s) {
    final app = AppStateScope.read(context);
    final g = PixelScope.of(context);
    // tabs above everything and at the same distance from the content as the
    // other pages of the server (ScreenBody): from one to another they do not
    // move
    final head = MsStack(
      gap: 24,
      children: [
        ServerTabs(space: widget.space, current: ServerTab.overview),
        ...sessionAlerts(context, s),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LagNotice(session: s),
            StatusPanel(
              session: s,
              onSave: _save,
              onStop: _stop,
              onRetry: () => _playAgain(app),
              onBack: () => _back(app),
            ),
          ],
        ),
      ],
    );
    final side = MsStack(
      gap: 32,
      children: [
        if (s.active) ...[AddressPanel(session: s), PlayersPanel(session: s)],
        FactsPanel(session: s),
        if (s.notices.isNotEmpty) NoticesPanel(session: s),
      ],
    );
    final console = SessionConsole(key: _consoleKey, session: s, searchFocus: _searchFocus);
    final pad = pagePadding(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _searchFocus.requestFocus,
      },
      child: FocusTraversalGroup(
        child: LayoutBuilder(
          builder: (context, box) {
            // up to the width of ScreenBody, from the left
            final width = math.min(box.maxWidth - pad * 2, g.d(MsWidths.page));
            final columns = width >= g.d(860);
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(pad, pad, box.maxWidth - pad - width, pad),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: g.d(24)),
                          child: head,
                        ),
                      ),
                      if (!columns) ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.only(bottom: g.d(32)),
                            child: side,
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: SizedBox(height: g.d(480), child: console),
                        ),
                      ] else
                        // like a control panel: the console goes down to the
                        // bottom, the column beside it scrolls on its own; the
                        // page scrolls only where the console would be too low
                        SliverLayoutBuilder(
                          builder: (context, c) => SliverToBoxAdapter(
                            child: SizedBox(
                              height: math.max(
                                g.d(400),
                                box.maxHeight - pad * 2 - c.precedingScrollExtent,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SizedBox(
                                    width: g.d(360),
                                    child: FocusTraversalGroup(
                                      child: SingleChildScrollView(child: side),
                                    ),
                                  ),
                                  SizedBox(width: g.d(24)),
                                  Expanded(child: FocusTraversalGroup(child: console)),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _save() {
    final s = _bound;
    if (s == null) return;
    if (s.saveNow() == SaveRequest.queued) {
      ToastScope.of(context).show(MsToastData(context.s.session.saveQueued));
    }
  }

  void _stop() => unawaited(_bound?.stop());

  void _back(AppState app) {
    app.closeSession();
    app.go(ServerRoute(widget.space));
  }
}
