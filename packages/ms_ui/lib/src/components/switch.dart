// On or off, at once.
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/spring.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'pressable.dart';

/// A switch of 56 by 32 with a target of 56 by 48.
///
/// Its name is [semanticLabel]: the text beside it belongs to the row
/// (`MsSettingRow`, `MsListRow`). Disabled when [onChanged] is null.
class MsSwitch extends StatelessWidget {
  const MsSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
    this.forcedStates,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String semanticLabel;
  final FocusNode? focusNode;
  final bool autofocus;
  final MsStates? forcedStates;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final enabled = onChanged != null;
    final box = MergeSemantics(
      child: Semantics(
        toggled: value,
        enabled: enabled,
        label: semanticLabel,
        child: MsPressable(
          enabled: enabled,
          onPressed: enabled ? () => onChanged!(!value) : null,
          focusNode: focusNode,
          autofocus: autofocus,
          forced: forcedStates,
          builder: (context, s) => ExcludeSemantics(
            child: SizedBox(
              width: g.d(56),
              height: g.d(48),
              child: Center(
                child: MsSurface(
                  corners: const MsCorners.all(2),
                  color: value ? c.primary : c.outline,
                  ink: c.onSurface,
                  overlay: s.overlay,
                  focused: s.focused,
                  child: SizedBox(
                    width: g.d(56),
                    height: g.d(32),
                    // 0 off, 1 on: the thumb goes from 16 at 8 to 24 at 28
                    child: MsSprung(
                      value: value ? 1 : 0,
                      builder: (context, t) {
                        final side = g.snap(g.d(16 + 8 * t));
                        return Stack(
                          children: [
                            Positioned(
                              left: g.snap(g.d(8 + 20 * t)),
                              top: g.snap(g.d(8 - 4 * t)),
                              width: side,
                              height: side,
                              child: MsSurface(
                                corners: MsCorners.all(value && !s.pressed ? 1 : 0),
                                color: value ? c.onPrimary : c.surface,
                                ink: c.primary,
                                child: value && t > .5
                                    ? const Center(child: MsIcon(MsIcons.check, size: 16))
                                    : null,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return enabled ? box : Opacity(opacity: .38, child: box);
  }
}
