// Parts shared by pages: browser tab title, page body (maximum width, design
// margins, hub offline notice), wrapping grids, a server's icon.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/hub_state.dart';

/// Secondary line of [MsListRow] with several short data: MsListRow splits it
/// and shows it as flat separated labels ([MsMeta]), without separators.
String listMeta(Iterable<String> items) => items.join(' · ');

/// Browser tab title: "[page] (`hub`)".
class PageTitle extends StatelessWidget {
  const PageTitle({super.key, required this.page, required this.child});

  final String page;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hub = HubStateScope.of(context).hub?.name;
    return Title(
      title: context.s.shell.pageTitle(page, hub),
      color: MsTheme.colorsOf(context).accent,
      child: child,
    );
  }
}

/// Width of [constraints] in design px.
double designWidth(BuildContext context, double logical) => logical / PixelScope.of(context).scale;

/// Page body: scrolls vertically, at most 1280 design px wide, side margins
/// between 16 and 24 px like `clamp(16px,4vw,24px)`, 24 above and 48 below; 16
/// between blocks. With the hub offline it shows the notice at the top.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.gap = 16, this.title});

  final List<Widget> children;
  final double gap;

  /// Browser tab title (see [PageTitle]).
  final String? title;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final app = HubStateScope.of(context);
    final body = LayoutBuilder(
      builder: (context, c) {
        final side = (designWidth(context, c.maxWidth) * .04).clamp(16.0, 24.0);
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(g.d(side), g.d(24), g.d(side), g.d(48)),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: g.d(MsSize.maxWidth)),
              child: MsStack(
                gap: gap,
                children: [
                  if (app.connection == HubConnection.offline) const OfflineBanner(),
                  ...children,
                ],
              ),
            ),
          ),
        );
      },
    );
    return title == null ? body : PageTitle(page: title!, child: body);
  }
}

/// «Hub not reachable» notice with «Retry».
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s.shell;
    return MsAlert(
      tone: MsAlertTone.warn,
      title: s.offlineTitle,
      text: s.offlineText(app.deps.retryEvery.inSeconds),
      actions: [
        MsButton(
          label: context.s.actions.retry,
          size: MsButtonSize.sm,
          icon: const MsIcon(MsIcons.refresh),
          onPressed: app.retry,
        ),
      ],
    );
  }
}

/// Grid of items at least [minWidth] design px wide (`repeat(auto-fit,
/// minmax(min(X,100%),1fr))`).
///
/// With [equal] the items of the same row are equally tall ([MsEqualRow]):
/// side-by-side panels end at the same height.
class AutoGrid extends StatelessWidget {
  const AutoGrid({
    super.key,
    required this.children,
    this.minWidth = 300,
    this.gap = 16,
    this.equal = false,
  });

  final List<Widget> children;
  final double minWidth;
  final double gap;

  /// Items of the same row equally tall.
  final bool equal;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        final gap = g.d(this.gap);
        // auto-fit: empty columns disappear and the items grow
        final cols = ((c.maxWidth + gap) / (g.d(minWidth) + gap)).floor().clamp(
          1,
          children.isEmpty ? 1 : children.length,
        );
        final w = g.phys(((c.maxWidth - gap * (cols - 1)) / cols * g.dpr).floorToDouble());
        if (equal && cols > 1) {
          // rows of equally tall columns; the last row keeps the same widths
          // with empty slots
          return MsStack(
            gap: this.gap,
            children: [
              for (var i = 0; i < children.length; i += cols)
                MsEqualRow(
                  gap: this.gap,
                  children: [
                    for (var j = i; j < i + cols; j++)
                      j < children.length ? children[j] : const SizedBox.shrink(),
                  ],
                ),
            ],
          );
        }
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final c in children) SizedBox(width: w, child: c)],
        );
      },
    );
  }
}

/// Side-by-side columns with a weight each, one below the other when there is
/// no room for [minWidth] design px each.
///
/// Side by side they are equally tall ([MsEqualRow]): a panel fills the column
/// with the foot at the bottom, a column of several panels uses
/// `MsStack(fillLast: true)` so the last one reaches the bottom of its
/// neighbor. With [equal] false each column stays as tall as its content (e.g.
/// a detail next to a long list).
class Columns extends StatelessWidget {
  const Columns({
    super.key,
    required this.children,
    this.minWidth = 360,
    this.gap = 16,
    this.equal = true,
  });

  final List<(int, Widget)> children;

  /// Equally tall columns when side by side.
  final bool equal;
  final double minWidth;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        final need = children.length * g.d(minWidth) + (children.length - 1) * g.d(gap);
        if (c.maxWidth < need) {
          return MsStack(gap: gap, children: [for (final e in children) e.$2]);
        }
        if (equal) {
          return MsEqualRow(
            gap: gap,
            flex: [for (final e in children) e.$1],
            children: [for (final e in children) e.$2],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: g.d(gap),
          children: [for (final e in children) Expanded(flex: e.$1, child: e.$2)],
        );
      },
    );
  }
}

/// Default texture of a server's box, stable per id.
MsTextureKind textureFor(String id) {
  const kinds = [
    MsTextureKind.grass,
    MsTextureKind.stone,
    MsTextureKind.amethyst,
    MsTextureKind.wood,
    MsTextureKind.copper,
    MsTextureKind.dirt,
    MsTextureKind.slate,
  ];
  var h = 0;
  for (final c in id.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return kinds[h % kinds.length];
}

/// Square box of a server: the HEAD's `server-icon.png` if there is one,
/// otherwise the default texture.
class SpaceIcon extends StatelessWidget {
  const SpaceIcon({super.key, required this.id, this.size = 48});

  final String id;

  /// Outer side in design px.
  final double size;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final app = HubStateScope.of(context);
    final inner = g.d(size - 8);
    final fallback = MsTexture(textureFor(id), width: inner, height: inner);
    final img = app.platform.networkImage(app.api.iconUrl(id));
    return SizedBox(
      width: g.d(size),
      height: g.d(size),
      child: MsSlot.square(
        side: size,
        child: img == null
            ? fallback
            : Image(
                image: img,
                width: inner,
                height: inner,
                fit: BoxFit.cover,
                // pixel icon: no smoothing
                filterQuality: FilterQuality.none,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}
