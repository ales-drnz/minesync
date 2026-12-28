// Nothing here yet, and nothing here for now.
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/step_clock.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'text.dart';

/// Instead of a list that is empty: why, and the one [action] that fills it.
class MsEmptyState extends StatelessWidget {
  const MsEmptyState({super.key, required this.icon, required this.title, this.text, this.action});

  final MsIconData icon;
  final String title;
  final String? text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    return Align(
      alignment: AlignmentDirectional.topStart,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: g.d(640)),
        child: MsSurface(
          corners: const MsCorners.all(5),
          color: MsSurfaceScope.raisedOf(context) ? c.surfaceContainerHighest : c.surfaceContainer,
          ink: c.onSurface,
          secondary: c.onSurfaceVariant,
          child: Padding(
            padding: EdgeInsets.all(g.d(MsTheme.phoneOf(context) ? 24 : 32)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: g.d(8),
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: g.d(8)),
                    child: MsIcon(icon, size: 48, color: c.onSurfaceVariant),
                  ),
                ),
                Semantics(header: true, child: MsText(title, role: MsTextRole.titleM)),
                if (text != null) MsText(text!),
                if (action != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(
                      padding: EdgeInsets.only(top: g.d(8)),
                      child: action,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A block that blinks while something loads, [height] dp high and as wide as
/// the space, or [width] dp, or [part] of the space.
///
/// Say what is loading once, on the list, with [MsLoading].
class MsSkeleton extends StatelessWidget {
  const MsSkeleton({super.key, this.width, this.part = 1, this.height = 16});

  final double? width;
  final double part;
  final double height;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final color = MsTheme.colorsOf(context).surfaceContainerHighest;
    final block = SizedBox(
      width: width == null ? null : g.d(width!),
      height: g.d(height),
      child: MsStepClock(
        steps: 2,
        every: const Duration(milliseconds: 600),
        builder: (context, step) => ColoredBox(color: color.withValues(alpha: step == 0 ? 1 : .5)),
      ),
    );
    return ExcludeSemantics(
      child: width != null || part == 1
          ? block
          : FractionallySizedBox(
              widthFactor: part,
              alignment: AlignmentDirectional.centerStart,
              child: block,
            ),
    );
  }
}

/// [MsSkeleton]s that a screen reader hears as [label]: "Loading".
class MsLoading extends StatelessWidget {
  const MsLoading({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    label: label,
    child: ExcludeSemantics(child: child),
  );
}
