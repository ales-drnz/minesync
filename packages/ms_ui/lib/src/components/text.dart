// Text in the styles of the type scale.
import 'package:flutter/widgets.dart';

import '../shape/surface.dart';
import '../theme.dart';

/// Colour of a text: [primary] and [secondary] are those of the surface it is
/// on, the others name a state and always go with a word or an icon.
enum MsTextTone { primary, secondary, accent, free, play, stale, error }

/// The colour of [tone] in [context].
Color msToneColor(BuildContext context, MsTextTone tone) {
  final c = MsTheme.colorsOf(context);
  return switch (tone) {
    MsTextTone.primary => MsSurfaceScope.inkOf(context),
    MsTextTone.secondary => MsSurfaceScope.secondaryOf(context),
    MsTextTone.accent => c.primary,
    MsTextTone.free => c.free,
    MsTextTone.play => c.play,
    MsTextTone.stale => c.stale,
    MsTextTone.error => c.error,
  };
}

/// Piece of [MsText.rich]; [strong] is bold.
@immutable
class MsSpan {
  const MsSpan(this.text, {this.strong = false});

  final String text;
  final bool strong;
}

/// Text in the style [role], in the colour [tone] of the surface it is on.
///
/// It wraps unless [maxLines] is given, and grows with the text size of the
/// system.
class MsText extends StatelessWidget {
  const MsText(
    String this.text, {
    super.key,
    this.role = MsTextRole.body,
    this.tone = MsTextTone.primary,
    this.color,
    this.strong = false,
    this.maxLines,
    this.align = TextAlign.start,
    this.semanticsLabel,
    this.fitWords = false,
  }) : spans = null;

  /// Text with bold parts.
  const MsText.rich(
    List<MsSpan> this.spans, {
    super.key,
    this.role = MsTextRole.body,
    this.tone = MsTextTone.primary,
    this.color,
    this.maxLines,
    this.align = TextAlign.start,
    this.semanticsLabel,
  }) : text = null,
       strong = false,
       fitWords = false;

  final String? text;
  final List<MsSpan>? spans;
  final MsTextRole role;
  final MsTextTone tone;

  /// Instead of [tone].
  final Color? color;

  /// Bold where the style is not.
  final bool strong;

  /// Lines before the ellipsis.
  final int? maxLines;
  final TextAlign align;
  final String? semanticsLabel;

  /// Makes a title smaller when its longest word does not fit, so that no word
  /// breaks in two. It measures the space, so not where intrinsic sizes are
  /// asked for.
  final bool fitWords;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? msToneColor(context, tone);
    final style = MsTheme.textOf(context, role, color: fg, weight: strong ? 700 : null);
    if (!fitWords) return _text(context, style);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final word = painter.minIntrinsicWidth;
        painter.dispose();
        final fits = !box.hasBoundedWidth || word <= box.maxWidth;
        final k = fits ? 1.0 : box.maxWidth / (word + 1);
        return _text(
          context,
          fits
              ? style
              : style.copyWith(
                  fontSize: style.fontSize! * k,
                  letterSpacing: style.letterSpacing! * k,
                ),
        );
      },
    );
  }

  Widget _text(BuildContext context, TextStyle style) => Text.rich(
    spans == null
        ? TextSpan(text: text)
        : TextSpan(
            children: [
              for (final s in spans!)
                TextSpan(
                  text: s.text,
                  style: s.strong ? const TextStyle(fontWeight: FontWeight.w700) : null,
                ),
            ],
          ),
    style: style,
    maxLines: maxLines,
    overflow: maxLines == null ? null : TextOverflow.ellipsis,
    textAlign: align,
    semanticsLabel: semanticsLabel,
  );
}
