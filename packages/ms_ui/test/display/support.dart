// Support for the "display" component goldens: same capture as
// test/support/golden.dart, with additional solid colours allowed by the
// purity check (composed shadows and dimming, textures, avatar eyes) and
// with the other schemes.
//
//   prato dark     at every dpr of goldenDprs -> goldens/<name>/dpr_X.png
//   prato light    at dpr 1.0                 -> goldens/<name>/prato_light.png
//   abisso dark    at dpr 1.0                 -> goldens/<name>/abisso_dark.png
//   abisso light   at dpr 1.0                 -> goldens/<name>/abisso_light.png
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

import '../support/golden.dart';

export '../support/golden.dart';

/// Solid colours allowed besides those of the scheme.
typedef ExtraColors = Iterable<Color> Function(MsColors c);

Iterable<Color> _none(MsColors c) => const [];

const _schemes = <(String, MsThemeData)>[
  ('prato_light', MsThemeData(brightness: Brightness.light)),
  ('abisso_dark', MsThemeData(palette: MsPalette.abisso)),
  ('abisso_light', MsThemeData(palette: MsPalette.abisso, brightness: Brightness.light)),
];

Future<void> _one(
  WidgetTester t,
  String file,
  Widget child,
  MsThemeData theme,
  double dpr, {
  required bool pure,
  required ExtraColors extra,
  required Size size,
}) async {
  // pure geometry is checked without text, the only antialiased thing
  debugHideText = pure;
  addTearDown(() => debugHideText = false);
  setGoldenView(t, dpr, size: size);
  await t.pumpWidget(goldenHost(dpr, child, theme: theme));
  await t.pump();
  final img = await captureGolden(t);
  if (pure) {
    final palette = schemePalette(theme.colors, extra: extra(theme.colors));
    final r = impurePixels(await pixelsOf(t, img), palette);
    expect(r.bad, 0, reason: '$file: ${r.samples}');
  }
  await expectLater(img, matchesGoldenFile(file));
  img.dispose();
}

/// Golden of [child] (rebuilt for each scheme) in prato dark at all dprs
/// and in the other schemes at dpr 1. With [pure] checks that there are
/// only scheme colours plus those of [extra].
Future<void> displayGoldens(
  WidgetTester t,
  String name,
  Widget Function() child, {
  bool pure = false,
  ExtraColors extra = _none,
  Size size = const Size(640, 600),
}) async {
  for (final dpr in goldenDprs) {
    await _one(
      t,
      'goldens/$name/dpr_${dpr.toStringAsFixed(2)}.png',
      child(),
      const MsThemeData(),
      dpr,
      pure: pure,
      extra: extra,
      size: size,
    );
  }
  for (final (scheme, theme) in _schemes) {
    await _one(
      t,
      'goldens/$name/$scheme.png',
      child(),
      theme,
      1.0,
      pure: pure,
      extra: extra,
      size: size,
    );
  }
}

/// Hosts [child] with theme [theme] at dpr 1 for behaviour tests.
Widget host(Widget child, {MsThemeData theme = const MsThemeData()}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: MsTheme(data: theme, child: child),
  ),
);

/// Gallery column with spacing in logical px.
Widget gallery(List<Widget> children, {double gap = 16, double? width}) => SizedBox(
  width: width,
  child: Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: gap,
    children: children,
  ),
);

/// Gallery row.
Widget row(List<Widget> children, {double gap = 12}) => Wrap(
  spacing: gap,
  runSpacing: gap,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: children,
);

/// Colours of all the textures at the sizes used in the gallery.
Iterable<Color> textureColors(MsColors c) => {
  for (final k in MsTextureKind.values) ...[
    ...MsPattern.texture(k).colorsFor(48, 48),
    ...MsPattern.texture(k).colorsFor(160, 64),
  ],
  ...MsPattern.blocks(c).colorsFor(320, 128),
  for (final p in MsPalette.values) ...MsPattern.horizon(c, p).colorsFor(320, 16),
};
