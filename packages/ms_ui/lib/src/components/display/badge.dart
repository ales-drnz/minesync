// Small indicators of ms.css: .ms-badge, .ms-pill, .ms-chip, the icon-only
// label (MsIconTag), .ms-lock, .ms-live and .ms-level. State is never left
// to colour alone: pills, locks and the live indicator also have a
// different pixel shape.
import 'package:flutter/widgets.dart';

import '../../pixel/grid.dart';
import '../../pixel/render.dart';
import '../../theme.dart';
import '../../tokens.g.dart';
import '../controls/core.dart' show msText;
import '../controls/tooltip.dart';
import 'avatar.dart';
import 'common.dart';
import 'text.dart';

/// Activity kind of a badge (`.ms-badge--*`).
enum MsBadgeKind {
  /// Neutral (--ms-panel-hi).
  neutral,

  /// Save on the hub (--ms-ok).
  push,

  /// Lock taken / start (--ms-info).
  lock,

  /// Lock released (neutral).
  stop,

  /// Forced release (--ms-err).
  force,

  /// Restore (--ms-accent).
  restore,

  /// Disk (--ms-warn).
  disk,

  /// Cleanup (neutral).
  gc,

  /// Server (neutral).
  server,

  /// Settings (neutral).
  settings,
}

/// Activity badge (`.ms-badge`): solid block at least 88 px wide and as
/// tall as pills, chips and small buttons (32, 24 inside [MsCompact]),
/// bold label, outline and shadow hairline at the bottom.
class MsBadge extends StatelessWidget {
  const MsBadge(this.label, {super.key, this.kind = MsBadgeKind.neutral});

  final String label;
  final MsBadgeKind kind;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final (bg, fg) = switch (kind) {
      MsBadgeKind.push => (c.ok, c.onOk),
      MsBadgeKind.lock => (c.info, c.onInfo),
      MsBadgeKind.force => (c.err, c.onErr),
      MsBadgeKind.restore => (c.accent, c.onAccent),
      MsBadgeKind.disk => (c.warn, c.onWarn),
      _ => (c.panelHi, c.text),
    };
    final compact = MsCompact.of(context);
    return PixelFrame(
      minWidth: 88,
      minHeight: compact ? 24 : 32,
      padding: EdgeInsets.fromLTRB(8, compact ? 0 : 2, 8, compact ? 0 : 2),
      outset: const EdgeInsets.all(2),
      centerX: true,
      centerY: true,
      repaintKey: (bg, c),
      painter: (p, w, h) {
        p.ring(0, 0, w, h, c.pxOutline);
        p.rect(0, 0, w, h, bg);
        p.rect(0, h - 2, w, 2, c.pxShadow);
      },
      child: MsText(label, kind: MsTextKind.labelSmall, color: fg, maxLines: 1),
    );
  }
}

/// Tone of [MsPill] and [MsAlert].
enum MsStatusTone {
  /// Neutral (--ms-text-2), solid square.
  neutral,

  /// Ok: solid square.
  ok,

  /// Warning: stepped triangle.
  warn,

  /// Error: cross.
  err,

  /// Information: small bar.
  info,
}

/// Colour and on-colour of a tone.
(Color, Color) msStatusColors(MsColors c, MsStatusTone tone) => switch (tone) {
  MsStatusTone.neutral => (c.text2, c.bg),
  MsStatusTone.ok => (c.ok, c.onOk),
  MsStatusTone.warn => (c.warn, c.onWarn),
  MsStatusTone.err => (c.err, c.onErr),
  MsStatusTone.info => (c.info, c.onInfo),
};

/// Draws the tone's shape in a [w]×8 px box starting at (x, y).
void msPaintStatusShape(PixelCanvas p, MsStatusTone tone, num x, num y, Color color) {
  switch (tone) {
    case MsStatusTone.neutral || MsStatusTone.ok:
      p.rect(x, y, 8, 8, color);
    case MsStatusTone.warn:
      // 10×8 triangle in 2 px steps
      p.rect(x + 4, y, 2, 2, color);
      p.rect(x + 2, y + 2, 6, 4, color);
      p.rect(x, y + 6, 10, 2, color);
    case MsStatusTone.err:
      // 8×8 cross
      for (final (cx, cy) in const [
        (0, 0),
        (6, 0),
        (2, 2),
        (4, 2),
        (2, 4),
        (4, 4),
        (0, 6),
        (6, 6),
      ]) {
        p.rect(x + cx, y + cy, 2, 2, color);
      }
    case MsStatusTone.info:
      p.rect(x, y, 4, 8, color);
  }
}

double _shapeWidth(MsStatusTone t) => switch (t) {
  MsStatusTone.warn => 10,
  MsStatusTone.info => 4,
  _ => 8,
};

/// Status pill (`.ms-pill`): pixel shape + text in the tone's colour,
/// neutral outline on --ms-panel; [solid] fills it with the tone's colour.
///
/// With [icon] (16 px, tone colour) the icon takes the place of the shape:
/// this makes pills like «Sola lettura» (padlock) or «senza riavvio»
/// (signal). 32 high, 24 inside [MsCompact].
class MsPill extends StatelessWidget {
  const MsPill(
    this.label, {
    super.key,
    this.tone = MsStatusTone.neutral,
    this.solid = false,
    this.icon,
  });

  final String label;
  final MsStatusTone tone;
  final bool solid;

  /// 16 px icon instead of the tone's shape: gets colour and size
  /// from [IconTheme].
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final (tint, on) = msStatusColors(c, tone);
    final bg = solid ? tint : c.panel;
    final fg = solid ? on : tint;
    final sw = _shapeWidth(tone);
    // in a panel head (MsCompact) 24 high like compact small buttons:
    // centred in the 40 px head, same space above and below
    final compact = MsCompact.of(context);
    final g = PixelScope.of(context);
    return PixelFrame(
      minHeight: compact ? 24 : 32,
      // same inner margin on the left and right
      padding: EdgeInsets.fromLTRB(
        compact ? 8 : 10,
        compact ? 0 : 2,
        compact ? 8 : 10,
        compact ? 0 : 2,
      ),
      outset: const EdgeInsets.all(2),
      centerX: true,
      centerY: true,
      repaintKey: (tone, solid, c),
      painter: (p, w, h) {
        // neutral outline like MsLock: the tone's colour is in the shape and
        // the text (solid: also in the background)
        p.ring(0, 0, w, h, solid ? tint : c.pxOutline);
        p.rect(0, 0, w, h, bg);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            IconTheme(
              data: IconThemeData(color: fg, size: g.d(16)),
              child: icon!,
            )
          else
            PixelBox(
              width: sw,
              height: 8,
              repaintKey: (tone, fg),
              painter: (p, w, h) => msPaintStatusShape(p, tone, 0, 0, fg),
            ),
          const PixelGap(8, 0),
          MsText(label, kind: MsTextKind.labelSmall, color: fg, maxLines: 1),
        ],
      ),
    );
  }
}

/// Variant of [MsChip].
enum MsChipTone {
  /// `.ms-chip`: --ms-panel-hi.
  neutral,

  /// `.ms-chip--accent`: fondo e inchiostro d'accento.
  accent,

  /// `.ms-chip--update`: accent fill with light hairline (update
  /// ready); usually clickable.
  update,
}

/// Chip (`.ms-chip`): compact label with optional icon, 32 high
/// (24 inside [MsCompact]).
///
/// With [onTap] it becomes a button: --ms-panel-hi background and outline
/// like buttons. Without it, it is data to read: --ms-panel background and
/// thin outline (--ms-px-shadow, the dividers' colour), so it does not look
/// clickable.
class MsChip extends StatelessWidget {
  const MsChip(
    this.label, {
    super.key,
    this.icon,
    this.tone = MsChipTone.neutral,
    this.onTap,
    this.forceFocus = false,
  });

  final String label;

  /// 16 px icon: gets colour and size from [IconTheme].
  final Widget? icon;
  final MsChipTone tone;
  final VoidCallback? onTap;
  final bool forceFocus;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final clickable = onTap != null;
    final (bg, fg) = switch (tone) {
      MsChipTone.neutral => (clickable ? c.panelHi : c.panel, c.text),
      MsChipTone.accent => (c.accentBg, c.accentInk),
      MsChipTone.update => (c.accent, c.onAccent),
    };
    // button outline only if clickable
    final edge = clickable ? c.pxOutline : c.pxShadow;
    final compact = MsCompact.of(context);
    return MsPressable(
      onTap: onTap,
      forceFocus: forceFocus,
      builder: (context, s) => Semantics(
        button: onTap != null,
        child: PixelFrame(
          minHeight: compact ? 24 : 32,
          padding: compact
              ? const EdgeInsets.fromLTRB(8, 0, 8, 0)
              : const EdgeInsets.fromLTRB(10, 2, 10, 2),
          outset: const EdgeInsets.all(2),
          centerX: true,
          centerY: true,
          repaintKey: (tone, clickable, s.focused, c),
          painter: (p, w, h) {
            p.ring(0, 0, w, h, edge);
            p.rect(0, 0, w, h, bg);
            if (tone == MsChipTone.update) p.rect(0, 0, w, 2, c.accentHi);
            if (s.focused) p.outline(-2, -2, w + 4, h + 4, c.focus);
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                IconTheme(
                  data: IconThemeData(color: fg, size: g.d(16)),
                  child: icon!,
                ),
                const PixelGap(6, 0),
              ],
              MsText(label, kind: MsTextKind.small, color: fg, weight: 600, maxLines: 1),
            ],
          ),
        ),
      ),
    );
  }
}

/// Icon-only label: 24×24 px square (2 px --ms-px-outline outline
/// included) on --ms-panel-hi like [MsChip], with a 16 px icon. For
/// exceptions readable at a glance in a row (e.g. «solo sul server»): the
/// meaning is in the [tooltip], which is also the label for screen readers.
/// The colour stays neutral.
class MsIconTag extends StatelessWidget {
  const MsIconTag(this.icon, {super.key, required this.tooltip});

  /// 16 px icon: gets colour and size from [IconTheme].
  final Widget icon;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    return MsTooltip(
      message: tooltip,
      child: Semantics(
        label: tooltip,
        container: true,
        excludeSemantics: true,
        child: PixelFrame(
          minWidth: 20,
          minHeight: 20,
          outset: const EdgeInsets.all(2),
          centerX: true,
          centerY: true,
          repaintKey: c,
          painter: (p, w, h) {
            p.ring(0, 0, w, h, c.pxOutline);
            p.rect(0, 0, w, h, c.panelHi);
          },
          child: IconTheme(
            data: IconThemeData(color: c.text, size: g.d(16)),
            child: SizedBox(
              width: g.d(16),
              height: g.d(16),
              child: Center(child: icon),
            ),
          ),
        ),
      ),
    );
  }
}

/// State of a server's lock.
enum MsLockState {
  /// Free: solid outline and empty square.
  free,

  /// In play: solid block and blinking "play" triangle.
  play,

  /// Stale (lost heartbeat): dashed outline and hourglass.
  stale,
}

/// Lock state (`.ms-lock`): three different shapes beyond the tint.
/// [meta] is the secondary text, not bold (e.g. the name of who is playing).
/// 32 high, 24 inside [MsCompact] (not [big]).
class MsLock extends StatefulWidget {
  const MsLock({
    super.key,
    required this.label,
    this.state = MsLockState.free,
    this.meta,
    this.big = false,
  });

  final String label;
  final MsLockState state;
  final String? meta;

  /// `.ms-lock--big`: 44 px high, 16/24 label.
  final bool big;

  @override
  State<MsLock> createState() => _MsLockState();
}

class _MsLockState extends State<MsLock> {
  // ms-blink 1.6 s in two steps: on, then at 35 %.
  final _blink = MsBlink(const Duration(milliseconds: 1600));

  void _sync() {
    final run = widget.state == MsLockState.play && !MsTheme.reducedMotionOf(context);
    if (run && !_blink.isAnimating) {
      _blink.repeat();
    } else if (!run && _blink.isAnimating) {
      _blink.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(MsLock old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final state = widget.state;
    final tint = switch (state) {
      MsLockState.free => c.lockFree,
      MsLockState.play => c.lockPlay,
      MsLockState.stale => c.lockStale,
    };
    final play = state == MsLockState.play;
    final bg = play ? tint : c.panel;
    final fg = play ? c.onInfo : tint;
    final dimFg = msBlend(fg, bg, .35);
    final big = widget.big;
    final labelKind = big ? MsTextKind.label : MsTextKind.labelSmall;
    final compact = !big && MsCompact.of(context);
    return PixelFrame(
      minHeight: big ? 44 : (compact ? 24 : 32),
      padding: big
          ? const EdgeInsets.fromLTRB(14, 8, 14, 8)
          : compact
          ? const EdgeInsets.fromLTRB(8, 0, 8, 0)
          : const EdgeInsets.fromLTRB(10, 4, 10, 4),
      outset: const EdgeInsets.all(2),
      centerX: true,
      centerY: true,
      repaintKey: (state, c),
      painter: (p, w, h) {
        switch (state) {
          case MsLockState.free:
            // neutral outline like «in gioco»: the colour is in the small
            // square and the text, not in a green border
            p.ring(0, 0, w, h, c.pxOutline);
            p.rect(0, 0, w, h, bg);
          case MsLockState.play:
            p.ring(0, 0, w, h, c.pxOutline);
            p.rect(0, 0, w, h, bg);
            p.rect(0, h - 2, w, 2, msBlend(const Color(0xFF000000), bg, .25));
          case MsLockState.stale:
            p.rect(0, 0, w, h, bg);
            p.dashedOutline(0, 0, w, h, tint);
        }
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _blink,
            builder: (context, _) {
              final on = _blink.value < .5;
              final color = on ? fg : dimFg;
              return PixelBox(
                width: state == MsLockState.play ? 8 : 10,
                height: 10,
                repaintKey: (state, color),
                painter: (p, w, h) => _paintLockShape(p, state, color),
              );
            },
          ),
          const PixelGap(8, 0),
          MsText(widget.label, kind: labelKind, color: fg, maxLines: 1),
          if (widget.meta != null) ...[
            const PixelGap(8, 0),
            MsText(widget.meta!, kind: MsTextKind.small, color: fg, weight: 600, maxLines: 1),
          ],
        ],
      ),
    );
  }
}

void _paintLockShape(PixelCanvas p, MsLockState s, Color color) {
  switch (s) {
    case MsLockState.free:
      // 10×10 empty square, border 2
      p.rect(0, 0, 10, 2, color);
      p.rect(0, 8, 10, 2, color);
      p.rect(0, 2, 2, 6, color);
      p.rect(8, 2, 2, 6, color);
    case MsLockState.play:
      // 8×10 "play" triangle in steps
      p.rect(0, 0, 2, 10, color);
      p.rect(2, 2, 2, 6, color);
      p.rect(4, 2, 2, 6, color);
      p.rect(6, 4, 2, 2, color);
    case MsLockState.stale:
      // hourglass: bar, central grain, bar
      p.rect(0, 0, 10, 2, color);
      p.rect(4, 4, 2, 2, color);
      p.rect(0, 8, 10, 2, color);
  }
}

/// Live indicator (`.ms-live`): --ms-ok small square with a blinking halo
/// and text; [online] false shows the empty square in --ms-err
/// (`.ms-live--off`). The blink is composed over [background] (default
/// --ms-bg-2, the background of title bar and header).
class MsLive extends StatefulWidget {
  const MsLive(this.label, {super.key, this.online = true, this.background});

  final String label;
  final bool online;
  final Color? background;

  @override
  State<MsLive> createState() => _MsLiveState();
}

class _MsLiveState extends State<MsLive> {
  // ms-blink 2 s in two steps: on, then at 35 %.
  final _blink = MsBlink(const Duration(milliseconds: 2000));

  void _sync() {
    final run = widget.online && !MsTheme.reducedMotionOf(context);
    if (run && !_blink.isAnimating) {
      _blink.repeat();
    } else if (!run && _blink.isAnimating) {
      _blink.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(MsLive old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final bg = widget.background ?? c.bg2;
    final online = widget.online;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _blink,
          builder: (context, _) {
            final dim = online && _blink.value >= .5;
            final dot = dim ? msBlend(c.ok, bg, .35) : c.ok;
            final halo = dim ? msBlend(c.okBg, bg, .35) : c.okBg;
            return PixelBox(
              width: 8,
              height: 8,
              repaintKey: (online, dot, halo, c.err),
              painter: (p, w, h) {
                if (online) {
                  // 2 px halo (box-shadow 0 0 0 2px) outside the box
                  p.rect(-2, -2, 12, 12, halo);
                  p.rect(0, 0, 8, 8, dot);
                } else {
                  p.rect(0, 0, 8, 2, c.err);
                  p.rect(0, 6, 8, 2, c.err);
                  p.rect(0, 2, 2, 4, c.err);
                  p.rect(6, 2, 2, 4, c.err);
                }
              },
            );
          },
        ),
        const PixelGap(8, 0),
        MsText(
          widget.label,
          kind: MsTextKind.small,
          weight: 600,
          color: online ? c.text2 : c.err,
          maxLines: 1,
        ),
      ],
    );
  }
}

/// Colour of an [MsLevel].
enum MsLevelTone {
  /// Accent (green).
  accent,

  /// Information (blue).
  info,

  /// Warning (yellow).
  warn,
}

/// "Level" counter (`.ms-level`, e.g. generation "#128"): accent block
/// with bold number.
class MsLevel extends StatelessWidget {
  const MsLevel(this.text, {super.key, this.semanticLabel, this.tone = MsLevelTone.accent});

  /// Block colour: says the kind (e.g. save, automatic, restore).
  final MsLevelTone tone;

  final String text;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    // 36 high (24 in a panel head, see MsCompact), as wide as the number
    // needs: «#2189» fits
    // face, bottom side (darker) and text
    final (face, side, ink) = switch (tone) {
      MsLevelTone.accent => (c.accent, c.accentLo, c.onAccent),
      MsLevelTone.info => (c.info, msBlend(const Color(0x4D000000), c.info), c.onInfo),
      MsLevelTone.warn => (c.warn, msBlend(const Color(0x4D000000), c.warn), c.onWarn),
    };
    final compact = MsCompact.of(context);
    final small = compact;
    return Semantics(
      label: semanticLabel,
      child: PixelFrame(
        minWidth: compact ? 32 : 40,
        minHeight: compact ? 24 : 36,
        padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8),
        outset: const EdgeInsets.all(2),
        centerX: true,
        centerY: true,
        repaintKey: (c, tone),
        painter: (p, w, h) {
          p.ring(0, 0, w, h, c.pxOutline);
          p.rect(0, 0, w, h, face);
          p.rect(0, h - 2, w, 2, side);
        },
        child: MsText(
          text,
          kind: small ? MsTextKind.small : MsTextKind.body,
          weight: 700,
          color: ink,
          maxLines: 1,
        ),
      ),
    );
  }
}

/// Short data side by side (author, time, size…) as flat labels: inset
/// background, no outline and no dot separators.
///
/// [MsMeta.split] splits an already joined row on « · ».
class MsMeta extends StatelessWidget {
  const MsMeta(this.items, {super.key, this.color, this.maxLines, this.more});

  /// A row « a · b · c » as separate labels.
  factory MsMeta.split(String line, {Key? key, Color? color, int? maxLines}) => MsMeta(
    [
      for (final p in line.split(' · '))
        if (p.trim().isNotEmpty) p.trim(),
    ],
    key: key,
    color: color,
    maxLines: maxLines,
  );

  final List<String> items;

  /// Text colour; normally the secondary one.
  final Color? color;

  /// With 1 the labels stay on one line and only those that fit whole are
  /// shown (none cut in half; only a first label wider than the whole row
  /// is shortened with an ellipsis); without a limit they wrap.
  final int? maxLines;

  /// On one line: text of the final label for the [hidden] ones not shown
  /// (e.g. «e altre 3»); without it, those that do not fit disappear.
  final String Function(int hidden)? more;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final fg = color ?? c.text2;
    // wrapping (without maxLines) even the text of a label wider than the
    // row wraps: no ellipsis
    Widget tag(String t) => PixelFrame(
      minHeight: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      centerX: true,
      centerY: true,
      repaintKey: c.inset,
      painter: (p, w, h) => p.rect(0, 0, w, h, c.inset),
      child: MsText(t, kind: MsTextKind.small, color: fg, weight: 500, maxLines: maxLines),
    );
    if (maxLines == 1) {
      // on one line: the labels are measured, those that fit are shown
      // and the first that does not fit is shortened with an ellipsis
      final style = msText(context, MsTextRole.sm, fg, weight: 500).toTextStyle(g);
      double natural(String t) {
        final tp = TextPainter(
          text: TextSpan(text: t, style: style),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final w = g.ceilToUnit(tp.width) + g.d(12);
        tp.dispose();
        return w;
      }

      return LayoutBuilder(
        builder: (context, box) {
          final gap = g.d(4);
          final widths = [for (final t in items) natural(t)];
          // how many fit whole, leaving room for the label of the others
          var k = items.length;
          for (; k > 0; k--) {
            var used = 0.0;
            for (var i = 0; i < k; i++) {
              used += widths[i] + (i > 0 ? gap : 0);
            }
            final m = more;
            if (k < items.length && m != null) used += gap + natural(m(items.length - k));
            if (used <= box.maxWidth) break;
          }
          final children = <Widget>[];
          for (var i = 0; i < k; i++) {
            if (i > 0) children.add(const PixelGap(4, 0));
            children.add(tag(items[i]));
          }
          final m = more;
          if (k == 0 && items.isNotEmpty) {
            // not even the first fits: shortened in the whole row
            children.add(SizedBox(width: box.maxWidth, child: tag(items.first)));
          } else if (k < items.length && m != null) {
            children
              ..add(const PixelGap(4, 0))
              ..add(tag(m(items.length - k)));
          }
          return Row(mainAxisSize: MainAxisSize.min, children: children);
        },
      );
    }
    return Wrap(spacing: g.d(4), runSpacing: g.d(4), children: [for (final t in items) tag(t)]);
  }
}

/// A player's name as a flat label, in the colour of their avatar
/// ([MsAvatarFace.primary]): each player is recognisable at a glance.
class MsNameTag extends StatelessWidget {
  const MsNameTag(this.name, {super.key});

  final String name;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final bg = msAvatarColor(c, MsAvatarFace.of(name).primary);
    return PixelFrame(
      minHeight: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      centerX: true,
      centerY: true,
      repaintKey: bg,
      painter: (p, w, h) => p.rect(0, 0, w, h, bg),
      child: MsText(
        name,
        kind: MsTextKind.small,
        color: MsAvatarFace.eyeColor,
        weight: 700,
        maxLines: 1,
      ),
    );
  }
}
