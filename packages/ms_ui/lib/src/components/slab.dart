// Large surfaces: the slab of a server, the hero of a page, panes.
import 'package:flutter/widgets.dart';

import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'picture.dart';
import 'pressable.dart';

/// A slab in the colours of one state, with corners of 5 cells.
///
/// With [onPressed] all of it is one link named [semanticLabel], and what is
/// inside keeps its own controls.
class MsSlab extends StatelessWidget {
  const MsSlab({
    super.key,
    required this.colors,
    required this.child,
    this.onPressed,
    this.semanticLabel,
    this.padding,
    this.focusNode,
    this.forcedStates,
  }) : assert(onPressed == null || semanticLabel != null, 'a link needs a name');

  final MsSlabColors colors;
  final Widget child;
  final VoidCallback? onPressed;
  final String? semanticLabel;

  /// In dp; 20, or 16 on a phone.
  final double? padding;
  final FocusNode? focusNode;
  final MsStates? forcedStates;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    Widget surface(MsStates s) => MsSurface(
      corners: MsCorners.all(s.pressed ? 3 : 5),
      color: colors.slab,
      ink: colors.ink,
      slab: colors,
      overlay: s.hovered || s.pressed ? .04 : 0,
      focused: s.focused,
      child: Padding(
        padding: EdgeInsets.all(g.d(padding ?? (MsTheme.phoneOf(context) ? 16 : 20))),
        child: child,
      ),
    );
    if (onPressed == null) {
      return Semantics(
        container: true,
        explicitChildNodes: semanticLabel != null,
        label: semanticLabel,
        child: surface(const MsStates()),
      );
    }
    return Semantics(
      container: true,
      link: true,
      label: semanticLabel,
      explicitChildNodes: true,
      onTap: onPressed,
      child: MsPressable(
        onPressed: onPressed,
        focusNode: focusNode,
        forced: forcedStates,
        childrenFocusable: true,
        builder: (context, s) => surface(s),
      ),
    );
  }
}

/// The top of a page about one server: [top], and [bottom] at its foot, with
/// the land of the server behind (not on a phone).
class MsHero extends StatelessWidget {
  const MsHero({
    super.key,
    required this.colors,
    required this.top,
    this.bottom,
    this.landscape,
    this.minHeight = 328,
    this.phoneLandscape = false,
  });

  final MsSlabColors colors;
  final Widget top;
  final Widget? bottom;

  /// Usually an [MsLandscape].
  final Widget? landscape;

  /// In dp; on a phone it is as high as its content.
  final double minHeight;

  /// Shows [landscape] on a phone too: the first run.
  final bool phoneLandscape;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final phone = MsTheme.phoneOf(context);
    final gap = SizedBox(height: g.d(phone ? 24 : 32));
    return MsSurface(
      corners: const MsCorners.all(5),
      color: colors.slab,
      ink: colors.ink,
      slab: colors,
      clip: landscape != null,
      child: Stack(
        children: [
          if (landscape != null && (!phone || phoneLandscape)) Positioned.fill(child: landscape!),
          ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: phone ? 0 : g.d(minHeight),
              minWidth: double.infinity,
            ),
            child: Padding(
              padding: EdgeInsets.all(g.d(phone ? 20 : 32)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  top,
                  if (bottom != null) Column(children: [gap, bottom!]),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A quiet panel for the detail of something: corners of 5 cells on
/// `surface-container`. With [page] it is the page itself, on `surface`.
class MsPane extends StatelessWidget {
  const MsPane({super.key, required this.child, this.padding, this.page = false});

  final Widget child;

  /// In dp; 24, 20 in a narrow window, 0 for the page.
  final double? padding;

  /// The pane that holds a page beside the navigation; it cuts what scrolls.
  final bool page;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    return MsSurface(
      corners: const MsCorners.all(5),
      color: page ? c.surface : c.surfaceContainer,
      ink: c.onSurface,
      secondary: c.onSurfaceVariant,
      raised: !page,
      clip: page,
      child: Padding(
        padding: EdgeInsets.all(g.d(padding ?? (page ? 0 : (MsTheme.stackOf(context) ? 20 : 24)))),
        child: child,
      ),
    );
  }
}
