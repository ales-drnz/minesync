// The console of a server: dark in every look.
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'button.dart';
import 'text.dart';

/// What a line of the console is about.
enum MsLineKind {
  info,

  /// Of little interest: progress, messages of MineSync.
  dim,
  warn,
  err,

  /// A player joined or left.
  join,

  /// Something went well.
  ok,

  /// A command that was sent.
  cmd,
}

/// One line of an [MsConsole].
@immutable
final class MsConsoleLine {
  const MsConsoleLine(
    this.text, {
    this.time = '',
    this.level = '',
    this.kind = MsLineKind.info,
    this.match = false,
  });

  final String text;
  final String time;
  final String level;
  final MsLineKind kind;

  /// Found by the search.
  final bool match;

  MsConsoleLine copyWith({bool? match}) =>
      MsConsoleLine(text, time: time, level: level, kind: kind, match: match ?? this.match);

  @override
  bool operator ==(Object other) =>
      other is MsConsoleLine &&
      other.text == text &&
      other.time == time &&
      other.level == level &&
      other.kind == kind &&
      other.match == match;

  @override
  int get hashCode => Object.hash(text, time, level, kind, match);
}

/// The output of a server, with a [toolbar] above and an [input] below.
///
/// Only the visible lines are built. While it is at the bottom it follows new
/// lines; scrolled back it stays still and a button with [liveLabel] goes back,
/// as the End key does. The text can be selected and copied.
///
/// Give it a height (`Expanded`, `SizedBox`); without one the output is
/// [fallbackHeight] dp high.
class MsConsole extends StatefulWidget {
  const MsConsole({
    super.key,
    required this.lines,
    required this.liveLabel,
    required this.semanticLabel,
    this.toolbar,
    this.input,
    this.footer,
    this.empty,
    this.wrap = true,
    this.announce = true,
    this.controller,
    this.fallbackHeight = 400,
  });

  /// From the oldest. The same list can be passed again after adding to it.
  final List<MsConsoleLine> lines;

  /// Text of the button that goes back to the end, given the lines not seen.
  final String Function(int newLines) liveLabel;
  final String semanticLabel;

  /// Filters and search.
  final Widget? toolbar;

  /// The field for commands.
  final Widget? input;

  /// Under the field: commands ready to send.
  final Widget? footer;

  /// Shown while there are no lines.
  final String? empty;

  /// False: one line each, cut where it ends.
  final bool wrap;

  /// Reads each new line.
  final bool announce;
  final ScrollController? controller;
  final double fallbackHeight;

  /// The lines as text, to copy them all.
  static String plainText(Iterable<MsConsoleLine> lines) =>
      lines.map((l) => [l.time, l.level, l.text].where((s) => s.isNotEmpty).join(' ')).join('\n');

  @override
  State<MsConsole> createState() => _MsConsoleState();
}

class _MsConsoleState extends State<MsConsole> {
  ScrollController? _own;
  ScrollController get _scroll => widget.controller ?? (_own ??= ScrollController());
  final _focus = FocusNode(debugLabel: 'MsConsole');
  bool _live = true;
  int _new = 0;
  late int _count = widget.lines.length;
  bool _jumping = false;

  @override
  void initState() {
    super.initState();
    _toEnd();
  }

  @override
  void didUpdateWidget(MsConsole old) {
    super.didUpdateWidget(old);
    final added = widget.lines.length - _count;
    _count = widget.lines.length;
    if (added > 0) {
      _live ? _toEnd() : _new += added;
    } else if (_count == 0) {
      _new = 0;
      _live = true;
    }
  }

  @override
  void dispose() {
    _own?.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _setLive(bool v) {
    if (v == _live) return;
    setState(() {
      _live = v;
      if (v) _new = 0;
    });
  }

  void _goLive() {
    _setLive(true);
    _toEnd();
  }

  void _toEnd([int tries = 3]) {
    if (_jumping) return;
    _jumping = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _jumping = false;
      if (!mounted || !_live || !_scroll.hasClients) return;
      final p = _scroll.position;
      if (p.pixels == p.maxScrollExtent) return;
      p.jumpTo(p.maxScrollExtent);
      // the height of lines that wrap is known only after they are laid out
      if (tries > 1) {
        _toEnd(tries - 1);
        SchedulerBinding.instance.scheduleFrame();
      }
    });
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0 && (n is ScrollUpdateNotification || n is UserScrollNotification)) {
      _setLive(n.metrics.pixels >= n.metrics.maxScrollExtent - PixelScope.of(context).d(10));
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final style = MsTheme.textOf(context, MsTextRole.mono, color: c.conText);
    final lines = widget.lines;
    final phone = MsTheme.phoneOf(context);
    final line = MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;

    Widget out = ListView.builder(
      controller: _scroll,
      padding: EdgeInsets.symmetric(vertical: g.d(12)),
      itemCount: lines.length,
      itemExtent: widget.wrap || phone ? null : line,
      itemBuilder: (context, i) => _Line(lines[i], style, wrap: widget.wrap, phone: phone),
    );
    // text is selected in the overlay; without one it can only be read
    out = Overlay.maybeOf(context) == null
        ? Focus(focusNode: _focus, child: out)
        : DefaultSelectionStyle(
            selectionColor: c.conMatch,
            child: SelectableRegion(
              focusNode: _focus,
              selectionControls: emptyTextSelectionControls,
              child: out,
            ),
          );
    final surface = MsSurface(
      corners: const MsCorners.all(3),
      color: c.conBg,
      ink: c.conText,
      secondary: c.conDim,
      raised: true,
      clip: true,
      child: Stack(
        children: [
          Positioned.fill(
            child: CallbackShortcuts(
              bindings: {const SingleActivator(LogicalKeyboardKey.end): _goLive},
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: out,
              ),
            ),
          ),
          if (lines.isEmpty && widget.empty != null)
            Positioned(
              left: g.d(20),
              right: g.d(20),
              top: g.d(12),
              child: MsText(widget.empty!, role: MsTextRole.mono, tone: MsTextTone.secondary),
            ),
          if (!_live)
            Positioned(
              left: 0,
              right: 0,
              bottom: g.d(12),
              child: Center(
                child: MsButton(
                  label: widget.liveLabel(_new),
                  icon: MsIcons.arrowDown,
                  variant: MsButtonVariant.primary,
                  size: MsButtonSize.small,
                  onPressed: _goLive,
                ),
              ),
            ),
          if (widget.announce && lines.isNotEmpty)
            Semantics(
              liveRegion: true,
              label: lines.last.text,
              child: const SizedBox.square(dimension: 1),
            ),
        ],
      ),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: widget.semanticLabel,
      child: LayoutBuilder(
        builder: (context, box) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: g.d(8),
          children: [
            ?widget.toolbar,
            if (box.hasBoundedHeight)
              Expanded(child: surface)
            else
              SizedBox(height: g.d(widget.fallbackHeight), child: surface),
            ?widget.input,
            ?widget.footer,
          ],
        ),
      ),
    );
  }
}

class _Line extends StatefulWidget {
  const _Line(this.line, this.style, {required this.wrap, required this.phone});

  final MsConsoleLine line;
  final TextStyle style;
  final bool wrap;
  final bool phone;

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final l = widget.line;
    final (Color ink, Color level, Color? bg) = switch (l.kind) {
      MsLineKind.info => (c.conText, c.conInfo, null),
      MsLineKind.dim => (c.conDim, c.conDim, null),
      MsLineKind.warn => (c.conWarn, c.conWarn, c.conWarnBg),
      MsLineKind.err => (c.conErr, c.conErr, c.conErrBg),
      MsLineKind.join => (c.conJoin, c.conDim, null),
      MsLineKind.ok => (c.conOk, c.conDim, null),
      MsLineKind.cmd => (c.conCmd, c.conDim, null),
    };
    Widget small(String text, Color color, double width, {TextAlign? align}) => SizedBox(
      width: g.d(width),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.clip,
        textAlign: align,
        style: widget.style.copyWith(color: color),
      ),
    );
    final text = Text(
      l.text,
      maxLines: widget.wrap ? null : 1,
      overflow: widget.wrap ? null : TextOverflow.ellipsis,
      style: MsTheme.textOf(
        context,
        MsTextRole.mono,
        color: ink,
        weight: l.kind == MsLineKind.cmd ? 700 : null,
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: ColoredBox(
        color: _hover ? c.conHover : (l.match ? c.conMatch : bg ?? const Color(0x00000000)),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: g.d(widget.phone ? 12 : 20)),
          child: widget.phone
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        small(l.time, c.conDim, 72),
                        small(l.level, level, 64, align: TextAlign.end),
                      ],
                    ),
                    text,
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: g.d(16),
                  children: [
                    small(l.time, c.conDim, 72),
                    small(l.level, level, 44),
                    Expanded(child: text),
                  ],
                ),
        ),
      ),
    );
  }
}
