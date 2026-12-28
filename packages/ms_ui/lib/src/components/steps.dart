// Where we are in a procedure.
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
/// those before it have a check. On a phone the others are only numbers.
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
    final phone = MsTheme.phoneOf(context);
    final wide = phone ? 4.0 : (MsTheme.stackOf(context) ? 1.4 : 1.8);
    final c =
        colors ??
        MsSurfaceScope.slabOf(context) ??
        MsSlabColors.of(MsTheme.colorsOf(context), MsTone.step);
    return Semantics(
      container: true,
      label: semanticLabel,
      value: at < n ? '$where, ${steps[at].label}' : where,
      child: ExcludeSemantics(
        child: MsSprung(
          value: at.toDouble(),
          builder: (context, pos) => Row(
            spacing: g.d(4),
            children: [
              for (var i = 0; i < n; i++)
                Expanded(
                  // the room of the current step follows the spring
                  flex: (1000 * (1 + (wide - 1) * (1 - (pos - i).abs()).clamp(0.0, 1.0))).round(),
                  child: _step(context, i, at, c, phone),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _step(BuildContext context, int i, int at, MsSlabColors c, bool phone) {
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
          padding: EdgeInsets.symmetric(horizontal: g.d(4)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: g.d(8),
            children: [
              if (done)
                const MsIcon(MsIcons.check, size: 16)
              else
                Text(step.skipped ? '–' : '${i + 1}', style: style),
              if (!phone || now)
                Flexible(
                  child: Text(
                    step.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
