// Support for the controls tests: golden with a purity check that also
// accepts the colours deterministically composed by the components (GIOCA
// fringe, spinner, knob lights), host with Overlay for menus and tooltips,
// test pixel icon.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_ui/src/components/controls/core.dart' show msBlend;

import '../support/golden.dart';

/// Schemes on which the "theme" goldens are generated besides prato dark.
const pratoLightTheme = MsThemeData(brightness: Brightness.light);
const abissoDarkTheme = MsThemeData(palette: MsPalette.abisso);

/// Colours composed with [msBlend] that the controls draw as solid.
List<Color> blendedColors(MsColors c) {
  Color b(Color fg, double a, Color bg) => msBlend(fg, a, bg);
  // yellow button (MsButtonVariant.warn): shades of --ms-warn
  final warnHover = b(const Color(0xFFFFFFFF), .12, c.warn);
  return [
    warnHover,
    b(const Color(0xFFFFFFFF), .3, c.warn),
    b(const Color(0xFF000000), .3, c.warn),
    for (final fg in [c.onWarn, c.text3])
      for (final bg in [c.warn, warnHover]) b(fg, .35, bg),
    // GIOCA fringe, normal/hover/pressed
    for (final face in [c.accent, c.accentHover])
      for (final a in [.9, .5]) b(c.accentHi, a, face),
    // spinner (.35 on every face)
    for (final fg in [c.text, c.onAccent, c.onErr, c.text3])
      for (final bg in [c.panelHi, c.overlay, c.accent, c.accentHover, c.err, c.errHover, c.bg])
        b(fg, .35, bg),
    // switch knob and lit well
    for (final knob in [c.text2, c.panel]) ...[
      b(const Color(0xffffffff), .35, knob),
      b(const Color(0xff000000), .30, knob),
    ],
    b(const Color(0xff000000), .25, c.ok),
  ];
}

/// Golden of [child] at the four dprs; with [pure] checks that every pixel
/// is a colour of the scheme (or a colour composed of [blendedColors]).
Future<void> expectControlGoldens(
  WidgetTester t,
  String name,
  Widget child, {
  MsThemeData theme = const MsThemeData(),
  bool pure = false,
  Size size = const Size(1200, 900),
  List<double> dprs = goldenDprs,
}) async {
  // pure geometry is checked without text, the only antialiased thing
  debugHideText = pure;
  addTearDown(() => debugHideText = false);
  final palette = schemePalette(theme.colors, extra: blendedColors(theme.colors));
  for (final dpr in dprs) {
    setGoldenView(t, dpr, size: size);
    await t.pumpWidget(
      goldenHost(
        dpr,
        Overlay.wrap(
          child: Padding(padding: const EdgeInsets.all(8), child: child),
        ),
        theme: theme,
      ),
    );
    await t.pump();
    final img = await captureGolden(t);
    if (pure) {
      final r = impurePixels(await pixelsOf(t, img), palette);
      expect(r.bad, 0, reason: '$name dpr $dpr: ${r.samples}');
    }
    await expectLater(img, matchesGoldenFile('goldens/$name/dpr_${dpr.toStringAsFixed(2)}.png'));
    img.dispose();
  }
}

/// Host for behaviour tests: theme, grid, Overlay and Navigator.
/// [WidgetsApp] provides the standard shortcuts (Tab, Esc, arrows).
Widget host(Widget child, {MsThemeData theme = const MsThemeData()}) => WidgetsApp(
  color: theme.colors.bg,
  debugShowCheckedModeBanner: false,
  builder: (context, _) => MsTheme(
    data: theme,
    child: Navigator(
      onGenerateRoute: (_) => PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => ColoredBox(
          color: theme.colors.bg,
          child: Align(alignment: Alignment.topLeft, child: child),
        ),
      ),
    ),
  ),
);

/// Test pixel icon (an 8x8 "disc") that uses the [IconTheme] colour.
class TestIcon extends StatelessWidget {
  const TestIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color!;
    final size = (IconTheme.of(context).size! / PixelScope.of(context).unit * 2).roundToDouble();
    return PixelBox(
      width: size,
      height: size,
      repaintKey: color,
      painter: (c, w, h) {
        final k = w / 8;
        c.rect(k, k, 6 * k, 2 * k, color);
        c.rect(k, 3 * k, 2 * k, 4 * k, color);
        c.rect(5 * k, 3 * k, 2 * k, 4 * k, color);
        c.rect(3 * k, 5 * k, 2 * k, 2 * k, color);
      },
    );
  }
}

/// Row with [gap] design px of space.
Widget row(BuildContext context, List<Widget> children, {double gap = 16}) => Row(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    for (var i = 0; i < children.length; i++) ...[if (i > 0) PixelGap(gap, 0), children[i]],
  ],
);

/// Golden of a gallery: prato dark at the four dprs, prato light and
/// abisso dark at 1.0 and 1.5.
void goldenSuite(
  String name,
  Widget Function() build, {
  bool pure = false,
  Size size = const Size(1200, 900),
}) {
  group('golden $name', () {
    testWidgets(
      'prato dark',
      (t) => expectControlGoldens(t, name, build(), pure: pure, size: size),
    );
    for (final (suffix, theme) in [
      ('prato_light', pratoLightTheme),
      ('abisso_dark', abissoDarkTheme),
    ]) {
      testWidgets(
        suffix,
        (t) => expectControlGoldens(
          t,
          '${name}_$suffix',
          build(),
          theme: theme,
          pure: pure,
          size: size,
          dprs: const [1.0, 1.5],
        ),
      );
    }
  });
}

/// Column with [gap] design px of space.
Widget column(List<Widget> children, {double gap = 16}) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    for (var i = 0; i < children.length; i++) ...[if (i > 0) PixelGap(0, gap), children[i]],
  ],
);

/// Fixed width in design px.
Widget width(double designPx, Widget child) => Builder(
  builder: (context) => SizedBox(width: PixelScope.of(context).d(designPx), child: child),
);

/// Row without context (for galleries).
Widget hrow(List<Widget> children, {double gap = 16}) =>
    Builder(builder: (context) => row(context, children, gap: gap));
