// Support for the tests of ms_ui: fonts, a host with the theme, goldens and
// pixels.
//
//   TZ=UTC flutter test --update-goldens   makes the goldens again
//   TZ=UTC flutter test                    compares them, with no tolerance
//
// Goldens are made and compared on Linux: elsewhere text is drawn differently.
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

/// The scales the steps are checked on.
const dprs = [1.0, 1.25, 1.5, 1.75, 2.0];

/// The looks, with the name of their golden.
const looks = {
  'prato_dark': MsThemeData(),
  'prato_light': MsThemeData(brightness: Brightness.light),
  'abisso_dark': MsThemeData(palette: MsPalette.abisso),
  'abisso_light': MsThemeData(palette: MsPalette.abisso, brightness: Brightness.light),
  'crimson_dark': MsThemeData(palette: MsPalette.crimson),
  'crimson_light': MsThemeData(palette: MsPalette.crimson, brightness: Brightness.light),
};

/// Loads the fonts of the package into the test engine.
Future<void> loadMsFonts() async {
  Future<void> family(String name, List<String> files) async {
    final l = FontLoader('packages/ms_ui/$name');
    for (final f in files) {
      l.addFont(rootBundle.load('packages/ms_ui/assets/fonts/$f'));
    }
    await l.load();
  }

  await family('AtkinsonHyperlegible', [
    'AtkinsonHyperlegible-Regular.ttf',
    'AtkinsonHyperlegible-Bold.ttf',
  ]);
  await family('JetBrainsMono', ['JetBrainsMono-wght.ttf']);
}

const _capture = Key('ms-capture');

/// [child] at the top left of a window of [size] with [theme].
Widget host(
  Widget child, {
  MsThemeData theme = const MsThemeData(),
  double dpr = 1,
  Size size = const Size(1200, 900),
  double textScale = 1,
  bool overlay = false,
}) {
  final body = Align(
    alignment: Alignment.topLeft,
    child: RepaintBoundary(
      key: _capture,
      child: ColoredBox(
        color: theme.colors.surface,
        child: Padding(padding: const EdgeInsets.all(8), child: child),
      ),
    ),
  );
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(
        size: size,
        devicePixelRatio: dpr,
        textScaler: TextScaler.linear(textScale),
      ),
      child: MsTheme(data: theme, child: overlay ? _app(body) : body),
    ),
  );
}

/// The keys of an app, as `WidgetsApp` gives them, and an overlay.
Widget _app(Widget body) => Shortcuts(
  shortcuts: WidgetsApp.defaultShortcuts,
  child: Actions(
    actions: WidgetsApp.defaultActions,
    child: FocusScope(
      autofocus: true,
      child: FocusTraversalGroup(child: Overlay.wrap(child: body)),
    ),
  ),
);

/// Sets the window of the tester.
void setView(WidgetTester t, {double dpr = 1, Size size = const Size(1200, 900)}) {
  t.view
    ..devicePixelRatio = dpr
    ..physicalSize = size * dpr;
  addTearDown(t.view.reset);
}

/// Shows [child] in a window of [size], with an overlay.
Future<void> show(
  WidgetTester t,
  Widget child, {
  MsThemeData theme = const MsThemeData(),
  Size size = const Size(1200, 900),
  double textScale = 1,
}) async {
  setView(t, size: size);
  await t.pumpWidget(host(child, theme: theme, size: size, textScale: textScale, overlay: true));
}

/// What [host] shows, in physical pixels.
Future<ui.Image> capture(WidgetTester t) async {
  final box = t.renderObject<RenderRepaintBoundary>(find.byKey(_capture));
  final dpr = t.view.devicePixelRatio;
  // whole pixels: a last part of a pixel would be half clear
  final size = Size((box.size.width * dpr).floor() / dpr, (box.size.height * dpr).floor() / dpr);
  // the only way to the layer of a boundary without a new render object
  // ignore: invalid_use_of_protected_member
  final layer = box.layer! as OffsetLayer;
  return (await t.runAsync(() => layer.toImage(Offset.zero & size, pixelRatio: dpr)))!;
}

/// Pixels as ARGB.
final class Pixels {
  Pixels(this.width, this.height, this._rgba);

  final int width;
  final int height;
  final Uint8List _rgba;

  int at(int x, int y) {
    final i = (y * width + x) * 4;
    return (_rgba[i + 3] << 24) | (_rgba[i] << 16) | (_rgba[i + 1] << 8) | _rgba[i + 2];
  }

  /// Every colour there is.
  Set<int> get colors => {
    for (var y = 0; y < height; y++)
      for (var x = 0; x < width; x++) at(x, y),
  };
}

Future<Pixels> pixels(WidgetTester t) async {
  final image = await capture(t);
  final bytes = (await t.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
  ))!;
  final out = Pixels(image.width, image.height, bytes.buffer.asUint8List());
  image.dispose();
  return out;
}
