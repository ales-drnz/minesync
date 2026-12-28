// Where we are in a procedure.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/spring.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';

/// One step of an [MsSteps].
@immutable
final class MsStep {
  const MsStep(this.label, {this.skipped = false});

  final String label;

  /// Not part of this procedure (no mods for a vanilla server): a dash instead
  /// of the number.
  final bool skipped;
}

/// The steps of a session or of a wizard; the [current] one is wider and solid,
/// those before it have a check. On a phone, and where a name does not fit, the
/// others are only numbers.
///
/// Read as one thing: [semanticLabel], then the position and the name of the
/// current step. [current] equal to the number of steps means all done.
class MsSteps extends StatelessWidget {
  const MsSteps({
    super.key,
    required this.steps,
    required this.current,
    required this.semanticLabel,
    this.positionLabel,
    this.colors,
  });

  final List<MsStep> steps;
  final int current;
  final String semanticLabel;

  /// "Step 2 of 4"; "2 / 4" without it.
  final String Function(int position, int total)? positionLabel;

  /// Without it, those of the slab it is on, or of [MsTone.step].
  final MsSlabColors? colors;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final n = steps.length;
    final at = current.clamp(0, n);
    final where = (positionLabel ?? (p, t) => '$p / $t')((at + 1).clamp(1, n), n);
    final c =
        colors ??
        MsSurfaceScope.slabOf(context) ??
        MsSlabColors.of(MsTheme.colorsOf(context), MsTone.step);
    return Semantics(
      container: true,
      label: semanticLabel,
      value: at < n ? '$where, ${steps[at].label}' : where,
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, box) {
            final roomy = MsTheme.stackOf(context) ? 1.4 : 1.8;
            final room = box.maxWidth - g.d(4) * (n - 1);
            final names = [for (final s in steps) _width(context, s.label)];
            // at rest, when the current one has its room
            bool fits(int i, double wide) =>
                names[i] <= room * (i == at ? wide : 1) / (n - 1 + (at < n ? wide : 1));
            final all =
                !MsTheme.phoneOf(context) &&
                [for (var i = 0; i < n; i++) i].every((i) => fits(i, roomy));
            final wide = all ? roomy : 4.0;
            return MsSprung(
              value: at.toDouble(),
              builder: (context, pos) => Row(
                spacing: g.d(4),
                children: [
                  for (var i = 0; i < n; i++)
                    Expanded(
                      // the room of the current step follows the spring
                      flex: (1000 * (1 + (wide - 1) * (1 - (pos - i).abs()).clamp(0.0, 1.0)))
                          .round(),
                      child: _step(
                        context,
                        i,
                        at,
                        c,
                        name: all || i == at,
                        wrap: i == at && !fits(i, wide),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// Of a step with the name [label], in one line.
  double _width(BuildContext context, String label) {
    final p = TextPainter(
      text: TextSpan(text: label, style: MsTheme.textOf(context, MsTextRole.label)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final w = p.width.ceilToDouble();
    p.dispose();
    final g = PixelScope.of(context);
    final number = MediaQuery.textScalerOf(context).scale(g.d(10));
    // the padding, the check or the number, the space after it
    return w + g.d(8 + 8) + math.max(MsIcon.widthOf(context, 16), number) + 1;
  }

  Widget _step(
    BuildContext context,
    int i,
    int at,
    MsSlabColors c, {
    required bool name,
    required bool wrap,
  }) {
    final g = PixelScope.of(context);
    final step = steps[i];
    final now = i == at;
    final done = i < at && !step.skipped;
    final ink = now ? c.onAccent : c.ink;
    final style = MsTheme.textOf(context, MsTextRole.label, color: ink);
    return MsSurface(
      corners: now
          ? const MsCorners.all(3)
          : MsCorners.horizontal(start: i == 0 ? 3 : 0, end: i == steps.length - 1 ? 3 : 0),
      color: now ? c.accent : (done ? c.relief : msBlend(c.ink, .06, c.slab)),
      ink: ink,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: g.d(48)),
        child: Padding(
          // alone, the check needs all of the narrowest step
          padding: EdgeInsets.symmetric(horizontal: name ? g.d(4) : 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: g.d(8),
            children: [
              if (done)
                const MsIcon(MsIcons.check, size: 16)
              else
                Text(step.skipped ? '–' : '${i + 1}', style: style),
              if (name)
                Flexible(
                  child: Text(
                    step.label,
                    maxLines: wrap ? null : 1,
                    // only while the room changes
                    overflow: wrap ? null : TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
