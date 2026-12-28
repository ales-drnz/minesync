// Theme: palette, light or dark, motion, interface size. It gives colours,
// text styles and the pixel grid to the components.
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/widgets.dart';

import 'shape/pixel_grid.dart';
import 'tokens.g.dart';

/// Colour palette.
enum MsPalette {
  /// Green (default).
  prato,

  /// Violet.
  abisso,

  /// Red, as the Nether: danger is orange here.
  crimson,
}

/// What the user chose for the look of the interface.
@immutable
final class MsThemeData {
  const MsThemeData({
    this.palette = MsPalette.prato,
    this.brightness = Brightness.dark,
    this.reducedMotion = false,
    this.sizeStep = 0,
  });

  final MsPalette palette;
  final Brightness brightness;

  /// No animation at all, even if the system does not ask for it.
  final bool reducedMotion;

  /// Interface size: physical pixels added to the 4 dp cell. At 100 % one step
  /// is a quarter more.
  final int sizeStep;

  MsColors get colors => switch ((palette, brightness)) {
    (MsPalette.prato, Brightness.dark) => pratoDark,
    (MsPalette.prato, Brightness.light) => pratoLight,
    (MsPalette.abisso, Brightness.dark) => abissoDark,
    (MsPalette.abisso, Brightness.light) => abissoLight,
    (MsPalette.crimson, Brightness.dark) => crimsonDark,
    (MsPalette.crimson, Brightness.light) => crimsonLight,
  };

  MsThemeData copyWith({
    MsPalette? palette,
    Brightness? brightness,
    bool? reducedMotion,
    int? sizeStep,
  }) => MsThemeData(
    palette: palette ?? this.palette,
    brightness: brightness ?? this.brightness,
    reducedMotion: reducedMotion ?? this.reducedMotion,
    sizeStep: sizeStep ?? this.sizeStep,
  );

  @override
  bool operator ==(Object other) =>
      other is MsThemeData &&
      other.palette == palette &&
      other.brightness == brightness &&
      other.reducedMotion == reducedMotion &&
      other.sizeStep == sizeStep;

  @override
  int get hashCode => Object.hash(palette, brightness, reducedMotion, sizeStep);
}

/// Text styles of the type scale (see [MsTypeScale]).
enum MsTextRole {
  /// Name in the hero, number of a version.
  display,

  /// Page heading, figures.
  headline,

  /// Name on a slab, title of a dialog.
  titleL,

  /// Section heading.
  titleM,

  /// Large buttons, title of a notice.
  titleS,

  /// Lead paragraph.
  bodyL,
  body,

  /// Second line.
  bodyS,

  /// Buttons and row titles.
  label,

  /// Small buttons and chips.
  labelS,

  /// Paths, versions, console.
  mono,

  /// An address to read aloud or copy.
  address,
}

/// The theme of the widgets below, with the [PixelScope] for the view.
class MsTheme extends StatelessWidget {
  const MsTheme({super.key, required this.data, required this.child});

  final MsThemeData data;
  final Widget child;

  static MsThemeData of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MsThemeScope>()?.data ?? const MsThemeData();

  static MsColors colorsOf(BuildContext context) => of(context).colors;

  /// True when nothing may move: the setting of the app or of the system.
  static bool reducedMotionOf(BuildContext context) =>
      of(context).reducedMotion || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  /// Up to [MsBreak.phone]: one column, smaller titles.
  static bool phoneOf(BuildContext context) => _widthOf(context) <= MsBreak.phone;

  /// Up to [MsBreak.stack]: pages in two columns stack.
  static bool stackOf(BuildContext context) => _widthOf(context) <= MsBreak.stack;

  /// Controls are at least 48 high: on a phone and wherever fingers are used.
  static bool touchOf(BuildContext context) =>
      phoneOf(context) ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Width of the window in design pixels.
  static double _widthOf(BuildContext context) =>
      (MediaQuery.maybeSizeOf(context)?.width ?? double.infinity) / PixelScope.of(context).scale;

  /// The style of [role]; the colour is the one around unless given.
  static TextStyle textOf(BuildContext context, MsTextRole role, {Color? color, int? weight}) {
    final t = switch (role) {
      MsTextRole.display => MsTypeScale.display,
      MsTextRole.headline => MsTypeScale.headline,
      MsTextRole.titleL => MsTypeScale.titleL,
      MsTextRole.titleM => MsTypeScale.titleM,
      MsTextRole.titleS => MsTypeScale.titleS,
      MsTextRole.bodyL => MsTypeScale.bodyL,
      MsTextRole.body => MsTypeScale.body,
      MsTextRole.bodyS => MsTypeScale.bodyS,
      MsTextRole.label => MsTypeScale.label,
      MsTextRole.labelS => MsTypeScale.labelS,
      MsTextRole.mono => MsTypeScale.mono,
      MsTextRole.address => MsTypeScale.address,
    };
    final compact = phoneOf(context);
    final size = compact ? t.compactSize : t.size;
    final line = compact ? t.compactLine : t.line;
    final w = weight ?? t.weight;
    final mono = role == MsTextRole.mono || role == MsTextRole.address;
    final tight = role == MsTextRole.display || role == MsTextRole.headline;
    final g = PixelScope.of(context);
    return TextStyle(
      fontFamily: mono ? 'JetBrainsMono' : 'AtkinsonHyperlegible',
      package: 'ms_ui',
      fontSize: g.d(size),
      height: line / size,
      leadingDistribution: TextLeadingDistribution.even,
      letterSpacing: tight ? g.d(size) * -.02 : 0,
      fontWeight: w >= 700 ? FontWeight.w700 : FontWeight.w400,
      fontVariations: mono ? [FontVariation('wght', w.toDouble())] : null,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: color,
      decoration: TextDecoration.none,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    return _MsThemeScope(
      data: data,
      child: PixelScope(
        grid: PixelGrid.forDpr(dpr, step: data.sizeStep),
        child: Builder(
          builder: (context) => DefaultTextStyle(
            style: textOf(context, MsTextRole.body, color: data.colors.onSurface),
            child: IconTheme(
              data: IconThemeData(color: data.colors.onSurface),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _MsThemeScope extends InheritedWidget {
  const _MsThemeScope({required this.data, required super.child});

  final MsThemeData data;

  @override
  bool updateShouldNotify(_MsThemeScope old) => old.data != data;
}
