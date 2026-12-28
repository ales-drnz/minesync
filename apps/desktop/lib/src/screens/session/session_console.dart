// Console of the server: filters, search, the lines and the command field.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';

/// Console filter by level.
enum ConsoleFilter { all, warn, err }

/// The lines on screen for a filter and a search. A line is read once: when
/// new ones arrive only those are added.
class ConsoleLines {
  /// Rows to show, oldest first: the same list as long as it only grows.
  List<MsConsoleLine> lines = [];

  /// Lines that contain [query].
  int matches = 0;

  /// Warnings and errors, and errors alone, whatever the filter.
  int warnings = 0;
  int errors = 0;

  String query = '';
  ConsoleFilter _filter = ConsoleFilter.all;
  AppStrings? _strings;
  SessionController? _session;
  int _epoch = 0;
  int _read = 0;

  void update(SessionController s, AppStrings strings, ConsoleFilter filter, String search) {
    final q = search.trim().toLowerCase();
    if (s != _session ||
        s.consoleEpoch != _epoch ||
        strings.lang != _strings?.lang ||
        filter != _filter ||
        q != query) {
      _session = s;
      _epoch = s.consoleEpoch;
      _strings = strings;
      _filter = filter;
      query = q;
      lines = [];
      matches = warnings = errors = _read = 0;
    }
    for (final all = s.console; _read < all.length; _read++) {
      _add(all[_read], strings);
    }
  }

  void _add(ConsoleEntry e, AppStrings s) {
    if (e.kind == ConsoleKind.err) errors++;
    if (e.isWarnOrErr) warnings++;
    final keep = switch (_filter) {
      ConsoleFilter.all => true,
      ConsoleFilter.warn => e.isWarnOrErr,
      ConsoleFilter.err => e.kind == ConsoleKind.err,
    };
    if (!keep) return;
    final text = e.note == null ? e.text : s.session.note(e.note!.name, e.args);
    final match = query.isNotEmpty && text.toLowerCase().contains(query);
    if (match) matches++;
    lines.add(
      MsConsoleLine(
        text,
        time: s.fmt.clockSeconds(e.at),
        level: e.level,
        match: match,
        kind: switch (e.kind) {
          ConsoleKind.info => MsLineKind.info,
          ConsoleKind.dim => MsLineKind.dim,
          ConsoleKind.warn => MsLineKind.warn,
          ConsoleKind.err => MsLineKind.err,
          ConsoleKind.join => MsLineKind.join,
          ConsoleKind.ok => MsLineKind.ok,
          ConsoleKind.cmd => MsLineKind.cmd,
        },
      ),
    );
  }
}

class SessionConsole extends StatefulWidget {
  const SessionConsole({super.key, required this.session, required this.searchFocus});

  final SessionController session;

  /// Focus of the search field (Ctrl+F of the page).
  final FocusNode searchFocus;

  @override
  State<SessionConsole> createState() => _SessionConsoleState();
}

class _SessionConsoleState extends State<SessionConsole> {
  final _lines = ConsoleLines();
  var _filter = ConsoleFilter.all;
  final _search = TextEditingController();
  final _command = TextEditingController();
  late final _commandFocus = FocusNode(debugLabel: 'console command', onKeyEvent: _onCommandKey);
  int? _historyAt;

  @override
  void dispose() {
    _search.dispose();
    _command.dispose();
    _commandFocus.dispose();
    super.dispose();
  }

  KeyEventResult _onCommandKey(FocusNode node, KeyEvent e) {
    final s = widget.session;
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final h = s.commandHistory;
    if (h.isEmpty) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
      _historyAt = ((_historyAt ?? h.length) - 1).clamp(0, h.length - 1);
    } else if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (_historyAt == null) return KeyEventResult.handled;
      final next = _historyAt! + 1;
      _historyAt = next >= h.length ? null : next;
    } else {
      return KeyEventResult.ignored;
    }
    final text = _historyAt == null ? '' : h[_historyAt!];
    _command.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    return KeyEventResult.handled;
  }

  Future<void> _send() async {
    final s = widget.session;
    final text = _command.text;
    if (text.trim().isEmpty) return;
    _command.clear();
    _historyAt = null;
    // the field stays ready for the next command (Enter would drop the
    // focus and the following keys would be lost)
    _commandFocus.requestFocus();
    try {
      await s.send(text);
    } on StateError {
      // server not started: the command stays in the history
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session.consoleRevision,
    builder: (context, _) => _console(context),
  );

  Widget _console(BuildContext context) {
    final s = widget.session;
    final t = context.s.session;
    final l = _lines..update(s, context.s, _filter, _search.text);
    final c = MsTheme.colorsOf(context);
    final running = s.phase == SessionPhase.running || s.phase == SessionPhase.saving;
    void fill(String cmd) {
      _command.value = TextEditingValue(
        text: cmd,
        selection: TextSelection.collapsed(offset: cmd.length),
      );
      _commandFocus.requestFocus();
    }

    return MsConsole(
      lines: l.lines,
      semanticLabel: t.consoleLabel,
      liveLabel: t.liveLabel,
      toolbar: Row(
        spacing: PixelScope.of(context).d(8),
        children: [
          MsSegmented<ConsoleFilter>(
            semanticLabel: t.filterLabel,
            value: _filter,
            onChanged: (f) => setState(() => _filter = f),
            segments: [
              MsSegment(value: ConsoleFilter.all, label: t.filterAll),
              MsSegment(value: ConsoleFilter.warn, label: t.filterWarn, count: '${l.warnings}'),
              MsSegment(value: ConsoleFilter.err, label: t.filterErr, count: '${l.errors}'),
            ],
          ),
          Expanded(
            child: MsTextInput(
              controller: _search,
              focusNode: widget.searchFocus,
              mono: true,
              placeholder: t.searchHint,
              semanticLabel: t.searchLabel,
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (l.query.isNotEmpty) MsText(t.results(l.matches), role: MsTextRole.bodyS),
          // square button as tall as the search field beside it
          MsButton.icon(
            icon: MsIcons.copy,
            label: t.copyLog,
            size: MsButtonSize.small,
            onPressed: () =>
                copyText(context, MsConsole.plainText(l.lines), done: context.s.actions.copied),
          ),
        ],
      ),
      input: Row(
        spacing: PixelScope.of(context).d(8),
        children: [
          Expanded(
            child: MsTextInput(
              controller: _command,
              focusNode: _commandFocus,
              mono: true,
              enabled: running,
              placeholder: t.commandHint,
              semanticLabel: t.commandLabel,
              onSubmitted: (_) => _send(),
            ),
          ),
          // as tall as the command field beside it
          MsButton(
            label: t.send,
            variant: MsButtonVariant.primary,
            onPressed: running ? _send : null,
          ),
        ],
      ),
      footer: MsWrap(
        children: [
          MsText(t.quick, role: MsTextRole.bodyS, color: c.conDim),
          for (final cmd in const ['list', 'say ', 'time set day', 'weather clear'])
            MsButton(
              label: cmd == 'say ' ? 'say …' : cmd,
              size: MsButtonSize.small,
              onPressed: running ? () => fill(cmd) : null,
            ),
        ],
      ),
    );
  }
}
