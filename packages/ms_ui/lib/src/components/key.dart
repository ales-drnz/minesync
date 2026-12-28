// The key: the only thing with a side.
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/spring.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import '../tokens.g.dart';
import 'pressable.dart';

/// Play, Start, Create the first server, Download: the action a page is for.
///
/// The face is 56 dp high, or 88 (80 on a phone) when [large], on a side of 8.
/// Under the pointer it rises by 4, pressed it goes down by 8. Disabled when
/// [onPressed] is null.
class MsKey extends StatelessWidget {
  const MsKey({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = MsIcons.play,
    this.large = false,
    this.warm = false,
    this.expand = false,
    this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
    this.forcedStates,
  });

  final String label;
  final VoidCallback? onPressed;
  final MsIconData icon;
  final bool large;

  /// In the colour of a server that does not respond: it takes something over.
  final bool warm;

  /// As wide as the space there is.
  final bool expand;
  final String? semanticLabel;
  final FocusNode? focusNode;
  final bool autofocus;
  final MsStates? forcedStates;

  // down in about 60 ms, without a bounce
  static const _down = (1.0, 20000.0);

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final height = !large ? 56.0 : (MsTheme.phoneOf(context) ? 80.0 : 88.0);
    final (rest, hover, down) = large ? (5, 6, 3) : (3, 4, 2);
    final (bg, ink, side) = warm
        ? (c.stale, c.onStale, c.staleRelief)
        : (c.primary, c.onPrimary, c.primarySide);
    final key = MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        label: semanticLabel ?? label,
        child: MsPressable(
          enabled: onPressed != null,
          onPressed: onPressed,
          focusNode: focusNode,
          autofocus: autofocus,
          forced: forcedStates,
          builder: (context, s) {
            final corners = MsCorners.all(s.pressed ? down : (s.hovered ? hover : rest));
            final face = MsSurface(
              corners: corners,
              color: bg,
              ink: ink,
              overlay: s.overlay,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: g.d(height)),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: g.d(expand ? 16 : (large ? 48 : 28))),
                  child: Row(
                    mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      MsIcon(icon, size: large ? 48 : 24),
                      SizedBox(width: g.d(large ? 20 : 12)),
                      Flexible(
                        child: Text(
                          label,
                          style: MsTheme.textOf(
                            context,
                            large ? MsTextRole.headline : MsTextRole.titleS,
                            color: ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
            return ExcludeSemantics(
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  Positioned.fill(
                    top: g.d(8),
                    child: MsSurface(corners: corners, color: side, focused: s.focused, lift: 2),
                  ),
                  Padding(
                    padding: EdgeInsets.only(bottom: g.d(8)),
                    child: MsSprung(
                      value: s.pressed ? 8 : (s.hovered ? -4 : 0),
                      spring: s.pressed ? _down : MsSprings.fastSpatial,
                      builder: (context, y) =>
                          Transform.translate(offset: Offset(0, g.snap(g.d(y))), child: face),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    return onPressed == null ? Opacity(opacity: .38, child: key) : key;
  }
}
