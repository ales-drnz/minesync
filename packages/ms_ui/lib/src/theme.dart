// Design system theme: palette (prato, abisso), light or dark, reduced
// motion and interface size. Provides colours, text styles and the pixel
// grid to the components.
import 'package:flutter/widgets.dart';

import 'pixel/grid.dart';
import 'pixel/text.dart';
import 'tokens.g.dart';

/// Colour palette.
enum MsPalette {
  /// Grass green on warm earth (default).
  prato,

  /// Amethyst purple on slate.
  abisso,
}

/// Theme settings chosen by the user.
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

  /// No animations (even if the system does not ask for it).
  final bool reducedMotion;

  /// Interface size: steps of one physical pixel per grid unit relative to
  /// the automatic choice (−1, 0, +1, +2).
  final int sizeStep;

  MsColors get colors => switch ((palette, brightness)) {
    (MsPalette.prato, Brightness.dark) => pratoDark,
    (MsPalette.prato, Brightness.light) => pratoLight,
    (MsPalette.abisso, Brightness.dark) => abissoDark,
    (MsPalette.abisso, Brightness.light) => abissoLight,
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

/// Typographic roles of the design.
enum MsTextRole { display, h1, h2, h3, lg, md, sm, label, con, mono }

/// Text styles for the roles.
final class MsTypography {
  const MsTypography();

  PixelTextStyle style(MsTextRole role, Color color, {int? weight}) {
    final (size, line) = switch (role) {
      MsTextRole.display => MsTypeScale.display,
      MsTextRole.h1 => MsTypeScale.h1,
      MsTextRole.h2 => MsTypeScale.h2,
      MsTextRole.h3 => MsTypeScale.h3,
      MsTextRole.lg => MsTypeScale.lg,
      MsTextRole.md => MsTypeScale.md,
      MsTextRole.sm => MsTypeScale.sm,
      MsTextRole.label => MsTypeScale.label,
      MsTextRole.con || MsTextRole.mono => MsTypeScale.con,
    };
    final w =
        weight ??
        switch (role) {
          MsTextRole.label ||
          MsTextRole.display ||
          MsTextRole.h1 ||
          MsTextRole.h2 ||
          MsTextRole.h3 => 700,
          _ => 400,
        };
    return PixelTextStyle(
      font: role == MsTextRole.con || role == MsTextRole.mono ? PixelFont.mono : PixelFont.sans,
      size: size,
      lineHeight: line,
      color: color,
      weight: w,
    );
  }
}

/// Provides the theme and the pixel grid to the components.
class MsTheme extends StatelessWidget {
  const MsTheme({super.key, required this.data, required this.child});

  final MsThemeData data;
  final Widget child;

  static MsThemeData of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MsThemeScope>()?.data ?? const MsThemeData();

  static MsColors colorsOf(BuildContext context) => of(context).colors;

  static MsTypography typographyOf(BuildContext context) => const MsTypography();

  /// True if animations must be skipped (setting or system).
  static bool reducedMotionOf(BuildContext context) =>
      of(context).reducedMotion || MediaQuery.disableAnimationsOf(context);

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    return _MsThemeScope(
      data: data,
      child: PixelScope(
        grid: PixelGrid.forDpr(dpr, step: data.sizeStep),
        child: DefaultTextStyle(
          style: TextStyle(color: data.colors.text),
          child: child,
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

/// Compact zone (a panel's head): status pills have no outline (small
/// square and text) and small buttons are short, so they stay aligned with
/// the panel content.
class MsCompact extends InheritedWidget {
  const MsCompact({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MsCompact>() != null;

  @override
  bool updateShouldNotify(MsCompact old) => false;
}
