// Work with a known end, and quantities.
import 'dart:ui' show SemanticsRole;

import 'package:flutter/widgets.dart';

import '../shape/pixel_grid.dart';
import '../shape/step_clock.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'text.dart';

/// The whole percentage of [fraction], rounded down: 100 only at the end. The
/// same as in `ms_l10n`, which has no Flutter to share it from here.
int wholePercent(double fraction) {
  // .58 * 100 is 57.99999999999999
  final n = (fraction * 100 + 1e-9).floor();
  return fraction < 1 && n > 99 ? 99 : n;
}

/// A bar of [value] from 0 to 1.
///
/// While work goes on it is a wave of blocks; [flat] is a quantity, as the
/// space of a disk, and does not move. With [label] there is a line above with
/// the label, in bold, and the figure at the right ([valueLabel], a percentage
/// without it).
class MsProgress extends StatelessWidget {
  const MsProgress({
    super.key,
    required this.value,
    this.label,
    this.semanticLabel,
    this.valueLabel,
    this.flat = false,
    this.tone,
    this.detail,
  }) : assert(label != null || semanticLabel != null, 'a bar needs a name');

  final double value;
  final String? label;
  final String? semanticLabel;
  final String? valueLabel;
  final bool flat;

  /// Without it, the accent of the slab it is on.
  final MsTone? tone;

  /// Second line below: speed, time left.
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final v = value.isFinite ? value.clamp(0.0, 1.0) : 0.0;
    final figure = valueLabel ?? '${wholePercent(v)}%';
    final color = tone != null
        ? MsSlabColors.of(c, tone!).accent
        : MsSurfaceScope.slabOf(context)?.accent ?? c.primary;
    final track = MsSurfaceScope.inkOf(context).withValues(alpha: .24);
    Widget bar(int step) => CustomPaint(
      size: Size(double.infinity, g.d(flat ? 8 : 12)),
      painter: _Bar(v, color, track, g, flat: flat, step: step),
    );
    return Semantics(
      container: true,
      role: SemanticsRole.progressBar,
      label: semanticLabel ?? label,
      value: figure,
      minValue: '0',
      maxValue: '100',
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: g.d(4),
          children: [
            if (label != null)
              Row(
                spacing: g.d(12),
                children: [
                  Expanded(child: MsText(label!)),
                  MsText(figure, role: MsTextRole.label),
                ],
              ),
            RepaintBoundary(
              child: MsStepClock(
                steps: 4,
                every: const Duration(milliseconds: 400),
                running: !flat && v < 1,
                builder: (context, step) => bar(step),
              ),
            ),
            if (detail != null) MsText(detail!, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
          ],
        ),
      ),
    );
  }
}

class _Bar extends CustomPainter {
  _Bar(this.value, this.color, this.track, this.g, {required this.flat, required this.step});

  final double value;
  final Color color;
  final Color track;
  final PixelGrid g;
  final bool flat;
  final int step;

  @override
  void paint(Canvas canvas, Size size) {
    final u = g.unit;
    final p = Paint()
      ..isAntiAlias = false
      ..color = color;
    void box(double x, double y, double w, double h) =>
        canvas.drawRect(Rect.fromLTWH(x, y, w, h), p);
    // whole blocks of 8, at least one; the track, 4 before and after it, and
    // the end mark take what is left
    final room = size.width - u * 3;
    final blocks = (room * value / (u * 2)).floor().clamp(1, 1 << 20);
    final done = blocks * u * 2;
    if (flat) {
      box(0, 0, done, u * 2);
    } else {
      for (var i = 0; i < blocks; i++) {
        final low = (i - step) % 4 >= 2;
        box(i * u * 2, low ? u : 0, u * 2, u * 2);
      }
    }
    final mid = g.snap((size.height - u) / 2);
    final end = g.snap(size.width) - u;
    p.color = track;
    if (end - u > done + u) box(done + u, mid, end - u - done - u, u);
    p.color = color;
    if (end >= done) box(end, mid, u, u);
  }

  @override
  bool shouldRepaint(_Bar old) =>
      old.value != value ||
      old.color != color ||
      old.track != track ||
      old.step != step ||
      old.flat != flat ||
      old.g != g;
}
