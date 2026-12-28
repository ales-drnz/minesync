// What is waiting to be applied.
import 'package:flutter/widgets.dart';

import '../layout/split_row.dart';
import '../layout/stack.dart';
import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import '../tokens.g.dart';
import 'text.dart';

/// The changes not applied yet, over the page: how many, which, and the
/// [actions]: a text button to drop them and a primary one to apply them.
///
/// Read again when the number changes.
class MsChangeBar extends StatelessWidget {
  const MsChangeBar({
    super.key,
    required this.count,
    required this.title,
    this.text,
    required this.actions,
  });

  final int count;

  /// After the number: "changes to apply".
  final String title;
  final String? text;
  final List<Widget> actions;

  static MsSlabColors _colors(MsColors c) => MsSlabColors(
    accent: c.inversePrimary,
    onAccent: c.onInversePrimary,
    slab: c.inverseSurface,
    ink: c.inverseOnSurface,
    relief: msBlend(c.inverseOnSurface, .12, c.inverseSurface),
  );

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final colors = _colors(MsTheme.colorsOf(context));
    final phone = MsTheme.phoneOf(context);
    final head = Semantics(
      liveRegion: true,
      container: true,
      label: ['$count $title', ?text].join(', '),
      child: ExcludeSemantics(
        child: Row(
          spacing: g.d(16),
          children: [
            MsText('$count', role: MsTextRole.headline),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MsText(title, role: MsTextRole.label),
                  if (text != null) MsText(text!, role: MsTextRole.bodyS),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return MsSurface(
      corners: const MsCorners.all(5),
      color: colors.slab,
      ink: colors.ink,
      slab: colors,
      child: Builder(
        builder: (context) => MsSurfaceScope.on(
          context,
          ink: colors.ink,
          focus: colors.ink,
          child: Padding(
            padding: phone
                ? EdgeInsets.all(g.d(16))
                : EdgeInsets.fromLTRB(g.d(24), g.d(16), g.d(16), g.d(16)),
            child: MsSplitRow(
              start: head,
              end: MsWrap(end: true, children: actions),
              minStart: 320,
              runGap: 16,
            ),
          ),
        ),
      ),
    );
  }
}
