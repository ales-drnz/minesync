// Server console (.ms-console): bar, virtualised output with
// .ms-line--dim/info/warn/err/join/ok/cmd/match rows, "torna live" button
// (.ms-console__live) and command line (.ms-console__input). Stays dark in
// both themes.
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../pixel/grid.dart';
import '../../pixel/render.dart';
import '../../pixel/text.dart';
import '../../theme.dart';
import '../../tokens.g.dart';
import 'common.dart';
import 'text.dart';

/// Console line kind.
enum MsLineKind {
  /// Information (normal text, level in --ms-con-info).
  info,

  /// Muted (progress, service messages).
  dim,

  /// Warning: yellow, faint background and 4 px bar on the left.
  warn,

  /// Error: red, faint background and 4 px bar on the left.
  err,

  /// A player joins or leaves (blue).
  join,

  /// Positive outcome (green).
  ok,

  /// Command sent (bold).
  cmd,
}

/// Console line. [time] and [level] are the first two columns (76 and
/// 56 px); [match] highlights a search match.
@immutable
class MsConsoleLine {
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

/// Server console.
///
/// The output is virtualised (only the visible rows are built) and handles
/// thousands of continuously appended rows. While at the bottom ("live")
/// new rows stay in view; if you scroll back the view stays still and the
/// "torna live" button appears with the number of rows that arrived (the
/// End key also returns to the bottom). Under an [Overlay] (as in
/// WidgetsApp) the text can be selected and copied with the mouse and
/// Ctrl+C; [MsConsole.plainText] gives the text of all the rows.
///
/// It must be placed in a parent of bounded height (e.g. [Expanded]);
/// otherwise the output is [fallbackHeight] high.
class MsConsole extends StatefulWidget {
  const MsConsole({
    super.key,
    required this.lines,
    required this.liveLabel,
    this.toolbar,
    this.input,
    this.footer,
    this.wrap = true,
    this.liveIcon,
    this.liveButtonBuilder,
    this.semanticLabel,
    this.announce = true,
    this.controller,
    this.onLiveChanged,
    this.prompt = '>',
    this.fallbackHeight = 400,
  });

  /// Rows to show, from the oldest. The same list can be passed after
  /// extending it: the length counts.
  final List<MsConsoleLine> lines;

  /// Text of the "torna live" button given the number of new rows (e.g.
  /// `(n) => '$n righe nuove · torna live'`).
  final String Function(int newLines) liveLabel;

  /// Content of the top bar (`.ms-console__bar`: filters, search,
  /// actions), on --ms-panel.
  final Widget? toolbar;

  /// Command field (`.ms-console__input`), preceded by [prompt].
  final Widget? input;

  /// Row under the field (quick commands), on the field's background.
  final Widget? footer;

  /// Wrapping of long rows (like `pre-wrap`); false = a single cut row, of
  /// fixed height (the fastest).
  final bool wrap;

  /// Icon of the "torna live" button (gets its colour from [IconTheme]).
  final Widget? liveIcon;

  /// Custom "torna live" button.
  final Widget Function(BuildContext context, int newLines, VoidCallback goLive)? liveButtonBuilder;

  /// Name of the console for assistive technologies.
  final String? semanticLabel;

  /// Announces the last row that arrived (live region, like `aria-live`).
  final bool announce;
  final ScrollController? controller;

  /// Called when entering or leaving live mode.
  final ValueChanged<bool>? onLiveChanged;
  final String prompt;

  /// Height of the output in design px if the parent does not limit it.
  final double fallbackHeight;

  /// Plain text of the rows (time, level and text separated by spaces),
  /// for "copy all".
  static String plainText(Iterable<MsConsoleLine> lines) =>
      lines.map((l) => [l.time, l.level, l.text].where((s) => s.isNotEmpty).join(' ')).join('\n');

  @override
  State<MsConsole> createState() => MsConsoleState();
}

/// State of [MsConsole]: [isLive], [newLines] and [goLive] for those who
/// use a GlobalKey.
class MsConsoleState extends State<MsConsole> {
  ScrollController? _own;
  ScrollController get _ctrl => widget.controller ?? (_own ??= ScrollController());
  final FocusNode _focus = FocusNode(debugLabel: 'MsConsole');

  bool _live = true;
  int _newLines = 0;
  int _lastLen = 0;
  bool _jumpScheduled = false;

  /// True if the view follows new rows.
  bool get isLive => _live;

  /// Rows that arrived since live mode was left.
  int get newLines => _newLines;

  @override
  void initState() {
    super.initState();
    _lastLen = widget.lines.length;
    _scheduleJump();
  }

  @override
  void didUpdateWidget(MsConsole oldWidget) {
    super.didUpdateWidget(oldWidget);
    final len = widget.lines.length;
    final delta = len - _lastLen;
    _lastLen = len;
    if (delta > 0) {
      if (_live) {
        _scheduleJump();
      } else {
        _newLines += delta;
      }
    } else if (delta < 0 && len == 0) {
      _newLines = 0;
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
      if (v) _newLines = 0;
    });
    widget.onLiveChanged?.call(v);
  }

  /// Goes back to the bottom and resumes following new rows.
  void goLive() {
    _setLive(true);
    _scheduleJump();
  }

  void _scheduleJump([int tries = 3]) {
    if (_jumpScheduled) return;
    _jumpScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _jumpScheduled = false;
      if (!mounted || !_live || !_ctrl.hasClients) return;
      final pos = _ctrl.position;
      if (pos.pixels != pos.maxScrollExtent) {
        pos.jumpTo(pos.maxScrollExtent);
        // the extent of wrapped rows is known after layout: it is
        // re-checked on the next frame
        if (tries > 1) {
          _scheduleJump(tries - 1);
          SchedulerBinding.instance.scheduleFrame();
        }
      }
    });
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is ScrollUpdateNotification || n is UserScrollNotification) {
      final m = n.metrics;
      final atEnd = m.pixels >= m.maxScrollExtent - PixelScope.of(context).d(10);
      _setLive(atEnd);
    }
    return false;
  }

  PixelTextStyle _style(MsColors c) =>
      PixelTextStyle(font: PixelFont.mono, size: 14, lineHeight: 20, color: c.conText);

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final style = _style(c);
    final lines = widget.lines;

    Widget out = ListView.builder(
      controller: _ctrl,
      padding: EdgeInsets.symmetric(vertical: g.d(12)),
      itemCount: lines.length,
      itemExtent: widget.wrap ? null : g.d(style.lineHeight),
      itemBuilder: (context, i) => _LineView(line: lines[i], style: style, wrap: widget.wrap),
    );
    // Selection requires an Overlay (present under WidgetsApp); without it,
    // the console stays read-only.
    if (Overlay.maybeOf(context) != null) {
      out = DefaultSelectionStyle(
        selectionColor: c.conMatch,
        child: SelectableRegion(
          focusNode: _focus,
          selectionControls: emptyTextSelectionControls,
          child: out,
        ),
      );
    } else {
      out = Focus(focusNode: _focus, child: out);
    }
    out = CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.end): goLive},
      child: NotificationListener<ScrollNotification>(onNotification: _onScroll, child: out),
    );

    final liveButton = _live
        ? null
        : (widget.liveButtonBuilder?.call(context, _newLines, goLive) ??
              _LiveButton(
                label: widget.liveLabel(_newLines),
                icon: widget.liveIcon,
                onTap: goLive,
              ));

    final outArea = Stack(
      children: [
        Positioned.fill(child: out),
        if (liveButton != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: g.d(6),
            child: Center(child: liveButton),
          ),
        if (widget.announce && lines.isNotEmpty)
          Positioned(
            left: 0,
            top: 0,
            width: 1,
            height: 1,
            child: Semantics(
              liveRegion: true,
              label: lines.last.text,
              child: const SizedBox.shrink(),
            ),
          ),
      ],
    );

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.toolbar != null)
          PixelFrame(
            padding: const EdgeInsets.all(8),
            repaintKey: c,
            painter: (p, w, h) {
              p.rect(0, 0, w, h, c.panel);
              p.rect(0, h - 2, w, 2, c.pxOutline);
            },
            child: widget.toolbar,
          ),
        Expanded(child: outArea),
        if (widget.input != null)
          PixelFrame(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
            repaintKey: c,
            painter: (p, w, h) {
              p.rect(0, 0, w, h, c.conInput);
              p.rect(0, 0, w, 2, c.pxOutline);
            },
            child: Row(
              children: [
                ExcludeSemantics(
                  child: PixelText(
                    widget.prompt,
                    style: style.copyWith(color: c.conOk, weight: 700),
                  ),
                ),
                const PixelGap(8, 0),
                Expanded(child: widget.input!),
              ],
            ),
          ),
        if (widget.footer != null)
          PixelFrame(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            repaintKey: c,
            painter: (p, w, h) => p.rect(0, 0, w, h, c.conInput),
            child: widget.footer,
          ),
      ],
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: widget.semanticLabel,
      child: LayoutBuilder(
        builder: (context, box) {
          double floor(double v) => (v / g.unit + 1e-6).floorToDouble() * g.unit;
          final w = box.hasBoundedWidth ? floor(box.maxWidth) : null;
          final h = box.hasBoundedHeight ? floor(box.maxHeight) : null;
          final frame = PixelFrame(
            outset: const EdgeInsets.all(2),
            padding: const EdgeInsets.all(2),
            repaintKey: c,
            painter: (p, w, h) {
              p.ring(0, 0, w, h, c.pxOutline);
              p.rect(0, 0, w, h, c.conBg);
              p.bevel(w, h, c.pxLight, c.pxShadow, inverted: true);
            },
            child: h == null
                ? SizedBox(height: g.d(widget.fallbackHeight), child: column)
                : SizedBox(height: h - g.d(8), child: column),
          );
          return SizedBox(width: w, height: h, child: frame);
        },
      ),
    );
  }
}

class _LineView extends StatefulWidget {
  const _LineView({required this.line, required this.style, required this.wrap});

  final MsConsoleLine line;
  final PixelTextStyle style;
  final bool wrap;

  @override
  State<_LineView> createState() => _LineViewState();
}

class _LineViewState extends State<_LineView> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final l = widget.line;
    final (Color fg, Color lvl, Color? bg, Color? bar) = switch (l.kind) {
      MsLineKind.info => (c.conText, c.conInfo, null, null),
      MsLineKind.dim => (c.conDim, c.conDim, null, null),
      MsLineKind.warn => (c.conWarn, c.conWarn, c.conWarnBg, c.conWarn),
      MsLineKind.err => (c.conErr, c.conErr, c.conErrBg, c.conErr),
      MsLineKind.join => (c.conJoin, c.conDim, null, null),
      MsLineKind.ok => (c.conOk, c.conDim, null, null),
      MsLineKind.cmd => (c.conCmd, c.conCmd, null, null),
    };
    final fill = _hover ? c.conHover : (l.match ? c.conMatch : bg);
    final bold = l.kind == MsLineKind.cmd;
    final base = widget.style.toTextStyle(g);
    TextStyle ts(Color col, {bool strong = false}) => base.copyWith(
      color: col,
      fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
      fontVariations: base.fontVariations == null
          ? null
          : [FontVariation('wght', strong ? 700 : 400)],
    );
    final maxLines = widget.wrap ? null : 1;
    Widget cell(String s, TextStyle st) => Text(
      s,
      style: st,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.clip,
      textScaler: TextScaler.noScaling,
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: PixelFrame(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        repaintKey: (fill, bar),
        painter: (p, w, h) {
          if (fill != null) p.rect(0, 0, w, h, fill);
          if (bar != null) p.rect(0, 0, 4, h, bar);
        },
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: g.d(76), child: cell(l.time, ts(c.conDim))),
            const PixelGap(12, 0),
            SizedBox(width: g.d(56), child: cell(l.level, ts(lvl, strong: true))),
            const PixelGap(12, 0),
            Expanded(
              child: Text(
                l.text,
                style: ts(fg, strong: bold),
                maxLines: maxLines,
                softWrap: widget.wrap,
                overflow: widget.wrap ? TextOverflow.clip : TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Default "torna live" button: small accent extruded block
/// (like `.ms-btn--primary.ms-btn--sm`), 4 px side.
class _LiveButton extends StatelessWidget {
  const _LiveButton({required this.label, required this.onTap, this.icon});

  final String label;
  final VoidCallback onTap;
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    return MsPressable(
      onTap: onTap,
      builder: (context, s) {
        final face = (s.hovered || s.pressed) ? c.accentHover : c.accent;
        final side = s.pressed ? 2.0 : 4.0;
        final shift = s.pressed ? g.unitPx : 0;
        return Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: PixelFrame(
            minHeight: 36,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            outset: const EdgeInsets.fromLTRB(2, 2, 2, 8),
            centerY: true,
            childShiftPhys: shift,
            repaintKey: (face, side, s.focused, c),
            painter: (p0, w, h) {
              final p = p0.shiftPhys(0, shift);
              p.rect(-2, 0, 2, h + side, c.pxOutline);
              p.rect(w, 0, 2, h + side, c.pxOutline);
              p.rect(0, -2, w, 2, c.pxOutline);
              p.rect(0, h + side, w, 2, c.pxOutline);
              p.rect(0, h, w, side, c.accentLo);
              p.rect(0, 0, w, h, face);
              p.rect(0, 0, w, 2, c.accentHi);
              if (s.focused) p0.outline(-4, -4, w + 8, h + 8 + 4, c.focus);
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  IconTheme(
                    data: IconThemeData(color: c.onAccent, size: g.d(16)),
                    child: icon!,
                  ),
                  const PixelGap(8, 0),
                ],
                MsText(label, kind: MsTextKind.small, weight: 600, color: c.onAccent, maxLines: 1),
              ],
            ),
          ),
        );
      },
    );
  }
}
