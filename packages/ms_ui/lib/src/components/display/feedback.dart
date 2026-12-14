// Indicators and messages of ms.css: .ms-spin (+ --lg), .ms-skel (+ --title,
// --text, --short, --sq), .ms-empty (+ --error), .ms-alert (+ --ok/--warn/
// --err), .ms-stat and .ms-facts.
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../../pixel/grid.dart';
import '../../pixel/render.dart';
import '../../icons/icon_data.dart';
import '../../icons/icons.g.dart';
import '../../icons/ms_icon.dart';
import '../../theme.dart';
import 'common.dart';
import 'text.dart';

/// Block spinner (`.ms-spin`): four muted 2×2 blocks and one lit that
/// rotates in steps (0.8 s). With reduced motion it stays still.
///
/// The muted blocks (35 %) are composed over [background] (default
/// --ms-panel) to stay solid colours.
class MsSpinner extends StatefulWidget {
  const MsSpinner({super.key, this.large = false, this.color, this.background, this.semanticLabel});

  /// `.ms-spin--lg`: 32 px.
  final bool large;

  /// Colour (default --ms-text).
  final Color? color;
  final Color? background;

  /// Label ("Caricamento"); without it, the spinner is decorative.
  final String? semanticLabel;

  @override
  State<MsSpinner> createState() => _MsSpinnerState();
}

class _MsSpinnerState extends State<MsSpinner> with SingleTickerProviderStateMixin {
  late final AnimationController _walk = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );

  void _sync() {
    final run = !MsTheme.reducedMotionOf(context);
    if (run && !_walk.isAnimating) {
      _walk.repeat();
    } else if (!run && _walk.isAnimating) {
      _walk
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void dispose() {
    _walk.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final fg = widget.color ?? c.text;
    final dim = msBlend(fg, widget.background ?? c.panel, .35);
    final k = widget.large ? 2 : 1;
    final box = AnimatedBuilder(
      animation: _walk,
      builder: (context, _) {
        final step = (_walk.value * 4).floor().clamp(0, 3);
        return PixelBox(
          width: 16.0 * k,
          height: 16.0 * k,
          repaintKey: (step, fg, dim),
          painter: (p, w, h) {
            const pos = [(0, 0), (10, 0), (10, 10), (0, 10)];
            for (final (x, y) in pos) {
              p.rect(x * k, y * k, 6 * k, 6 * k, dim);
            }
            final (x, y) = pos[step];
            p.rect(x * k, y * k, 6 * k, 6 * k, fg);
          },
        );
      },
    );
    final framed = widget.large
        ? Padding(padding: EdgeInsets.all(PixelScope.of(context).d(8)), child: box)
        : box;
    if (widget.semanticLabel == null) return ExcludeSemantics(child: framed);
    return Semantics(
      role: SemanticsRole.loadingSpinner,
      label: widget.semanticLabel,
      child: ExcludeSemantics(child: framed),
    );
  }
}

/// Loading placeholder block (`.ms-skel`): --ms-panel-hi with a striped
/// band that slides (1.4 s in 10 steps); still with reduced motion.
/// Excluded from semantics (decorative).
class MsSkeleton extends StatefulWidget {
  const MsSkeleton({super.key, this.width, this.widthFactor = 1, this.height = 16});

  /// `.ms-skel--title`: 24 high, 60 % wide.
  const MsSkeleton.title({super.key}) : width = null, widthFactor = .6, height = 24;

  /// `.ms-skel--text`: 90 % wide.
  const MsSkeleton.text({super.key}) : width = null, widthFactor = .9, height = 16;

  /// `.ms-skel--short`: 40 % wide.
  const MsSkeleton.short({super.key}) : width = null, widthFactor = .4, height = 16;

  /// `.ms-skel--sq`: 48×48.
  const MsSkeleton.square({super.key}) : width = 48, widthFactor = 1, height = 48;

  /// Fixed width in design px (takes precedence over [widthFactor]).
  final double? width;

  /// Fraction of the available width.
  final double widthFactor;

  /// Height in design px.
  final double height;

  @override
  State<MsSkeleton> createState() => _MsSkeletonState();
}

class _MsSkeletonState extends State<MsSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _shine = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  void _sync() {
    final run = !MsTheme.reducedMotionOf(context);
    if (run && !_shine.isAnimating) {
      _shine.repeat();
    } else if (!run && _shine.isAnimating) {
      _shine
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final stripe = msBlend(c.overlay, c.panelHi, .7);
    final reduced = MsTheme.reducedMotionOf(context);
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final avail = box.hasBoundedWidth ? box.maxWidth / g.unit * 2 : 0.0;
          final w = widget.width ?? ((avail * widget.widthFactor) / 2 + 1e-6).floorToDouble() * 2;
          return AnimatedBuilder(
            animation: _shine,
            builder: (context, _) {
              final step = (_shine.value * 10).floor().clamp(0, 9);
              return PixelBox(
                width: w,
                height: widget.height,
                repaintKey: (step, reduced, c),
                painter: (p, w, h) {
                  p.rect(0, 0, w, h, c.panelHi);
                  if (reduced) return;
                  final bw = ((w * .4) / 2).round() * 2.0;
                  final x0 = ((bw * (-1 + 3.8 * step / 10)) / 2).round() * 2.0;
                  for (var x = x0; x < x0 + bw; x += 12) {
                    final l = x < 0 ? 0.0 : x;
                    var r = x + 8;
                    if (r > x0 + bw) r = x0 + bw;
                    if (r > w) r = w;
                    if (r > l) p.rect(l, 0, r - l, h, stripe);
                  }
                },
              );
            },
          );
        },
      ),
    );
  }
}

/// Empty or error state (`.ms-empty`, `.ms-empty--error`): 96×96
/// illustration, title, text and action, centred. The error variant has
/// the "alert" role (announced).
class MsEmptyState extends StatelessWidget {
  const MsEmptyState({
    super.key,
    required this.title,
    this.text,
    this.art,
    this.action,
    this.error = false,
  });

  final String title;
  final String? text;

  /// Pixel illustration (hosted in 96×96).
  final Widget? art;

  /// Main action (usually a button).
  final Widget? action;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final content = Padding(
      padding: EdgeInsets.symmetric(horizontal: g.d(24), vertical: g.d(40)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: g.d(12),
        children: [
          if (art != null)
            SizedBox.square(
              dimension: g.d(96),
              child: Center(child: art),
            ),
          MsText.h3(
            title,
            tone: error ? MsTextTone.err : MsTextTone.primary,
            align: TextAlign.center,
          ),
          if (text != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: g.d(420)),
              child: MsText(text!, tone: MsTextTone.secondary, align: TextAlign.center),
            ),
          ?action,
        ],
      ),
    );
    return Semantics(
      container: true,
      role: error ? SemanticsRole.alert : null,
      child: Center(widthFactor: 1, child: content),
    );
  }
}

/// Tone of [MsAlert].
enum MsAlertTone { info, ok, warn, err }

/// Persistent alert (`.ms-alert`): faint background of the tone, 6 px bar
/// on the left and outline in the tone's colour, icon, title, text and
/// actions. It is announced: "alert" role for errors, "status" for the
/// other tones (the roles imply the live region).
///
/// Without [icon] it shows the tone's icon (info, check, warning, cross).
/// The icon sits at the top, on the title's first line, and is not centred
/// on the text block as in [MsIconRow]: the alert is a paragraph that can
/// run over many lines, and the icon accompanies the title.
///
/// Margins: 16 px visible on the left (after the 6 bar) and on the right,
/// 12 above and below.
class MsAlert extends StatelessWidget {
  const MsAlert({
    super.key,
    required this.title,
    this.text,
    this.icon,
    this.actions = const [],
    this.tone = MsAlertTone.info,
  });

  final String title;
  final String? text;

  /// 16 px icon: gets the tone's colour from [IconTheme]. Default is the
  /// tone's one.
  final Widget? icon;
  final List<Widget> actions;
  final MsAlertTone tone;

  /// Default icon of [tone].
  static MsIconData toneIcon(MsAlertTone tone) => switch (tone) {
    MsAlertTone.info => MsIcons.info,
    MsAlertTone.ok => MsIcons.check,
    MsAlertTone.warn => MsIcons.warn,
    MsAlertTone.err => MsIcons.x,
  };

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final (tint, bg) = switch (tone) {
      MsAlertTone.info => (c.info, c.infoBg),
      MsAlertTone.ok => (c.ok, c.okBg),
      MsAlertTone.warn => (c.warn, c.warnBg),
      MsAlertTone.err => (c.err, c.errBg),
    };
    final ico = icon ?? MsIcon(toneIcon(tone));
    return Semantics(
      container: true,
      role: tone == MsAlertTone.err ? SemanticsRole.alert : SemanticsRole.status,
      child: MsUnitWidth(
        child: PixelFrame(
          // the 6 px bar sits inside the left margin (22): 16 px are
          // visible on the left and on the right
          padding: const EdgeInsets.fromLTRB(22, 12, 16, 12),
          outset: const EdgeInsets.all(2),
          repaintKey: (tone, c),
          painter: (p, w, h) {
            p.ring(0, 0, w, h, tint);
            p.rect(0, 0, w, h, bg);
            p.rect(0, 0, 6, h, tint);
          },
          // actions centred on the text height; the icon stays on the title
          child: Row(
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: g.d(4)),
                      child: IconTheme(
                        data: IconThemeData(color: tint, size: g.d(16)),
                        child: ico,
                      ),
                    ),
                    const PixelGap(12, 0),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MsText(title, weight: 700),
                          if (text != null) MsText.small(text!),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (actions.isNotEmpty) ...[
                const PixelGap(12, 0),
                Wrap(
                  spacing: g.d(8),
                  runSpacing: g.d(8),
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Statistic (`.ms-stat`): 40 px icon, large value with tabular digits
/// and pixel label; value and label wrap, without ellipsis. [detail] sits
/// below the label, in the same column.
class MsStat extends StatelessWidget {
  const MsStat({
    super.key,
    required this.value,
    required this.label,
    this.icon,
    this.iconTone = MsTextTone.accent,
    this.detail,
  });

  /// Indent, in design px, of the value and label column when there is an
  /// icon (icon 40 + gap 16): apps use it to align detail rows below the
  /// label.
  static const double textInset = 56;

  final String value;
  final String label;

  /// Content below the label (e.g. a detail row), indented along with
  /// it.
  final Widget? detail;

  /// Icon: gets colour and size (48) from [IconTheme].
  final Widget? icon;
  final MsTextTone iconTone;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final head = Semantics(
      container: true,
      label: '$value $label',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            // just the icon, without a box: the value next to it is enough
            // to give it weight
            IconTheme(
              data: IconThemeData(color: msToneColor(c, iconTone), size: g.d(40)),
              child: icon!,
            ),
            const PixelGap(16, 0),
          ],
          // value and label wrap, without ellipsis
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MsText(value, kind: MsTextKind.h2, weight: 700, tabular: true),
                MsText(label, kind: MsTextKind.labelSmall, tone: MsTextTone.secondary),
              ],
            ),
          ),
        ],
      ),
    );
    if (detail == null) return head;
    // the detail sits below the label, in its column; the icon stays
    // centred on value and label
    return Semantics(
      container: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          head,
          Padding(
            padding: EdgeInsets.only(left: icon == null ? 0 : g.d(textInset), top: g.d(4)),
            child: detail,
          ),
        ],
      ),
    );
  }
}

/// Entry of [MsFacts].
@immutable
class MsFact {
  const MsFact(this.term, this.value, {this.child});

  final String term;
  final String value;

  /// Custom content instead of [value] (which stays for
  /// semantics).
  final Widget? child;
}

/// Definition list (`.ms-facts`): terms in --ms-text-2 on the left,
/// values in bold; rows 6 px apart, columns 16 px.
///
/// Entries with an [MsFact.child] (pill, button) sit in [MsCompact]
/// (pills 24, small buttons 32) and the term is vertically centred on the
/// value. [termWidth] fixes the terms column (design px), so side-by-side
/// panels can share it; without it, it is as wide as the longest term.
/// Under 360 px of width the term goes above the value.
class MsFacts extends StatelessWidget {
  const MsFacts(this.facts, {super.key, this.termWidth});

  final List<MsFact> facts;

  /// Width of the terms column in design px, without the 16 px of
  /// distance from the value.
  final double? termWidth;

  /// Width (design px) under which term and value stack.
  static const double narrowWidth = 360;

  Widget _value(MsFact f) =>
      f.child == null ? MsText.small(f.value, weight: 600) : MsCompact(child: f.child!);

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < g.d(narrowWidth)) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < facts.length; i++) ...[
                if (i > 0) const PixelGap(0, 8),
                MsText.small(facts[i].term, tone: MsTextTone.secondary),
                const PixelGap(0, 2),
                _value(facts[i]),
              ],
            ],
          );
        }
        final tw = termWidth;
        return Table(
          columnWidths: {
            0: tw == null ? const IntrinsicColumnWidth() : FixedColumnWidth(g.d(tw + 16)),
            1: const FlexColumnWidth(),
          },
          children: [
            for (var i = 0; i < facts.length; i++)
              TableRow(
                children: [
                  TableCell(
                    // a custom value is taller than the text: the
                    // term centres on it
                    verticalAlignment: facts[i].child == null
                        ? TableCellVerticalAlignment.top
                        : TableCellVerticalAlignment.middle,
                    child: Padding(
                      padding: EdgeInsets.only(right: g.d(16), top: i == 0 ? 0 : g.d(6)),
                      child: MsText.small(facts[i].term, tone: MsTextTone.secondary),
                    ),
                  ),
                  TableCell(
                    verticalAlignment: facts[i].child == null
                        ? TableCellVerticalAlignment.top
                        : TableCellVerticalAlignment.middle,
                    child: Padding(
                      padding: EdgeInsets.only(top: i == 0 ? 0 : g.d(6)),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        heightFactor: 1,
                        child: _value(facts[i]),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}
