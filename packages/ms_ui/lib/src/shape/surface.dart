// The surface everything stands on: a stepped shape in one colour, its springs
// and its focus shape; and what the things on it need to know about it.
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../theme.dart';
import '../tokens.g.dart';
import 'pixel_grid.dart';
import 'spring.dart';
import 'stepped_border.dart';

/// [fg] at opacity [alpha] over [bg], as an opaque colour in 8-bit arithmetic,
/// so that it is the same on every machine.
Color msBlend(Color fg, double alpha, Color bg) {
  final a = (alpha * 255).round();
  int ch(double f, double b) =>
      ((f * 255).round() * a + (b * 255).round() * (255 - a) + 127) ~/ 255;
  return Color.fromARGB(255, ch(fg.r, bg.r), ch(fg.g, bg.g), ch(fg.b, bg.b));
}

/// The state that gives its colours to a slab, a notice, a mark or a text.
enum MsTone {
  /// Free, good.
  free,

  /// Playing, information.
  play,

  /// Not responding, warning.
  stale,

  error,

  /// No state: off, nothing to say.
  neutral,

  /// The steps of a procedure.
  step,
}

/// The five colours of a slab. What is on it uses only these.
@immutable
final class MsSlabColors {
  const MsSlabColors({
    required this.accent,
    required this.onAccent,
    required this.slab,
    required this.ink,
    required this.relief,
  });

  /// The colours of [tone] in [c].
  factory MsSlabColors.of(MsColors c, MsTone tone) => switch (tone) {
    MsTone.free => MsSlabColors(
      accent: c.free,
      onAccent: c.onFree,
      slab: c.freeContainer,
      ink: c.onFreeContainer,
      relief: c.freeRelief,
    ),
    MsTone.play => MsSlabColors(
      accent: c.play,
      onAccent: c.onPlay,
      slab: c.playContainer,
      ink: c.onPlayContainer,
      relief: c.playRelief,
    ),
    MsTone.stale => MsSlabColors(
      accent: c.stale,
      onAccent: c.onStale,
      slab: c.staleContainer,
      ink: c.onStaleContainer,
      relief: c.staleRelief,
    ),
    MsTone.error => MsSlabColors(
      accent: c.error,
      onAccent: c.onError,
      slab: c.errorContainer,
      ink: c.onErrorContainer,
      relief: msBlend(c.onErrorContainer, .12, c.errorContainer),
    ),
    MsTone.neutral => MsSlabColors(
      accent: c.inverseSurface,
      onAccent: c.inverseOnSurface,
      slab: c.surfaceContainerHigh,
      ink: c.onSurface,
      relief: c.surfaceContainerHighest,
    ),
    MsTone.step => MsSlabColors(
      accent: c.chosen,
      onAccent: c.onChosen,
      slab: c.surfaceContainer,
      ink: c.onSurface,
      relief: c.surfaceContainerHighest,
    ),
  };

  /// The accent of [tone] on a slab without colour: every server that is not
  /// being played.
  factory MsSlabColors.quiet(MsColors c, MsTone tone) {
    final t = MsSlabColors.of(c, tone);
    final n = MsSlabColors.of(c, MsTone.neutral);
    return MsSlabColors(
      accent: t.accent,
      onAccent: t.onAccent,
      slab: n.slab,
      ink: n.ink,
      relief: n.relief,
    );
  }

  final Color accent;
  final Color onAccent;
  final Color slab;
  final Color ink;
  final Color relief;

  /// Surface of a tonal button on the slab.
  Color get tonal => msBlend(ink, .14, slab);

  @override
  bool operator ==(Object other) =>
      other is MsSlabColors &&
      other.accent == accent &&
      other.onAccent == onAccent &&
      other.slab == slab &&
      other.ink == ink &&
      other.relief == relief;

  @override
  int get hashCode => Object.hash(accent, onAccent, slab, ink, relief);
}

/// What the nearest surface says to the things on it: the colour of the text,
/// of the second line and of the focus shape, and which tone stands out.
class MsSurfaceScope extends InheritedWidget {
  const MsSurfaceScope({
    super.key,
    required this.ink,
    required this.secondary,
    required this.focus,
    this.raised = false,
    this.slab,
    required super.child,
  });

  final Color ink;
  final Color secondary;

  /// Colour of the focus shape.
  final Color focus;

  /// True on rows, dialogs and quiet panels: fields and segments take
  /// `surface-container-highest` to stand out.
  final bool raised;

  /// The colours of the slab or notice around, if any.
  final MsSlabColors? slab;

  static MsSurfaceScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MsSurfaceScope>();

  /// Colour of the text on the nearest surface.
  static Color inkOf(BuildContext context) =>
      maybeOf(context)?.ink ?? MsTheme.colorsOf(context).onSurface;

  /// Colour of the second line on the nearest surface.
  static Color secondaryOf(BuildContext context) =>
      maybeOf(context)?.secondary ?? MsTheme.colorsOf(context).onSurfaceVariant;

  static Color focusOf(BuildContext context) =>
      maybeOf(context)?.focus ?? MsTheme.colorsOf(context).onSurface;

  static bool raisedOf(BuildContext context) => maybeOf(context)?.raised ?? false;

  static MsSlabColors? slabOf(BuildContext context) => maybeOf(context)?.slab;

  /// Sets the colour of the text, of the icons and of the second line below
  /// [context]; what is not given stays as it is around.
  static Widget on(
    BuildContext context, {
    required Color ink,
    Color? secondary,
    Color? focus,
    bool? raised,
    MsSlabColors? slab,
    required Widget child,
  }) {
    final up = maybeOf(context);
    return MsSurfaceScope(
      ink: ink,
      secondary: secondary ?? ink,
      focus: focus ?? focusOf(context),
      raised: raised ?? up?.raised ?? false,
      // a neutral surface on a slab has its own colours again
      slab: slab ?? (raised == null ? up?.slab : null),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: ink),
        child: IconTheme.merge(
          data: IconThemeData(color: ink),
          child: child,
        ),
      ),
    );
  }

  /// The colours of the page again: for what is shown over it (menus, tooltips)
  /// but built below a slab.
  static Widget page(BuildContext context, {required Widget child}) {
    final c = MsTheme.colorsOf(context);
    return MsSurfaceScope(
      ink: c.onSurface,
      secondary: c.onSurfaceVariant,
      focus: c.onSurface,
      child: child,
    );
  }

  @override
  bool updateShouldNotify(MsSurfaceScope old) =>
      old.ink != ink ||
      old.secondary != secondary ||
      old.focus != focus ||
      old.raised != raised ||
      old.slab != slab;
}

/// A stepped surface behind [child].
///
/// When [corners] change they follow the fast spatial spring through whole
/// cells, [overlay] the fast effect one and [color] the effect one. With
/// [focused] the same shape, one cell larger and 4 dp wider on every side, is
/// painted behind; leave 4 dp around it inside scroll views.
class MsSurface extends StatefulWidget {
  const MsSurface({
    super.key,
    this.corners = MsCorners.none,
    this.color,
    this.ink,
    this.secondary,
    this.raised,
    this.slab,
    this.overlay = 0,
    this.focused = false,
    this.focusColor,
    this.clip = false,
    this.lift = 0,
    this.child,
  });

  final MsCorners corners;

  /// Null paints nothing but the [overlay].
  final Color? color;

  /// Colour of the text and icons on it, and of the overlay.
  final Color? ink;

  /// Colour of the second line on it; [ink] without it.
  final Color? secondary;

  /// See [MsSurfaceScope.raised].
  final bool? raised;

  /// See [MsSurfaceScope.slab].
  final MsSlabColors? slab;

  /// How much of [ink] covers [color]: .08 hovered, .12 pressed, .04 for a slab.
  final double overlay;
  final bool focused;
  final Color? focusColor;

  /// Cuts [child] with the same shape.
  final bool clip;

  /// Extra room of the focus shape above, in cells: the side of a key.
  final int lift;
  final Widget? child;

  @override
  State<MsSurface> createState() => _MsSurfaceState();
}

class _MsSurfaceState extends State<MsSurface> with TickerProviderStateMixin {
  late final _shape = MsSpringDriver(this, _tick);
  late final _overlay = MsSpringDriver(this, _tick);
  late final _color = MsSpringDriver(this, _tick);
  late List<double> _fromCorners = _list(widget.corners);
  late double _fromOverlay = widget.overlay;
  Color? _fromColor;

  static List<double> _list(MsCorners c) => [
    c.tl.toDouble(),
    c.tr.toDouble(),
    c.br.toDouble(),
    c.bl.toDouble(),
  ];

  void _tick() => setState(() {});

  @override
  void initState() {
    super.initState();
    _fromColor = widget.color;
  }

  List<double> _corners(MsSurface w) {
    final to = _list(w.corners);
    final t = _shape.value;
    return [for (var i = 0; i < 4; i++) _fromCorners[i] + (to[i] - _fromCorners[i]) * t];
  }

  double _overlayNow(MsSurface w) => _fromOverlay + (w.overlay - _fromOverlay) * _overlay.value;

  Color? _colorNow(MsSurface w) {
    final t = _color.value.clamp(0.0, 1.0);
    final a = _fromColor;
    final b = w.color;
    // a surface that appears or goes has nothing to mix with
    if (t >= 1 || a == null || b == null) return b;
    return Color.lerp(a, b, t);
  }

  @override
  void didUpdateWidget(MsSurface old) {
    super.didUpdateWidget(old);
    final animate = !MsTheme.reducedMotionOf(context);
    if (old.corners != widget.corners) {
      _fromCorners = _corners(old);
      _shape.start(MsSprings.fastSpatial, animate: animate);
    }
    if (old.overlay != widget.overlay) {
      _fromOverlay = _overlayNow(old);
      _overlay.start(MsSprings.fastEffect, animate: animate);
    }
    if (old.color != widget.color) {
      _fromColor = _colorNow(old);
      _color.start(MsSprings.effect, animate: animate);
    }
  }

  @override
  void dispose() {
    _shape.dispose();
    _overlay.dispose();
    _color.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = widget.ink;
    final base = _colorNow(widget);
    final over = _overlayNow(widget).clamp(0.0, 1.0);
    final at = [for (final k in _corners(widget)) k.round().clamp(0, 7)];
    final under = ink ?? MsSurfaceScope.inkOf(context);
    return _SurfaceBox(
      grid: PixelScope.of(context),
      corners: MsCorners(at[0], at[1], at[2], at[3]),
      color: over == 0
          ? base
          : (base == null ? under.withValues(alpha: over) : msBlend(under, over, base)),
      focusColor: widget.focused ? widget.focusColor ?? MsSurfaceScope.focusOf(context) : null,
      clip: widget.clip,
      lift: widget.lift,
      child: ink == null || widget.child == null
          ? widget.child
          : MsSurfaceScope.on(
              context,
              ink: ink,
              secondary: widget.secondary,
              focus: widget.focusColor,
              raised: widget.raised,
              slab: widget.slab,
              child: widget.child!,
            ),
    );
  }
}

class _SurfaceBox extends SingleChildRenderObjectWidget {
  const _SurfaceBox({
    required this.grid,
    required this.corners,
    required this.color,
    required this.focusColor,
    required this.clip,
    required this.lift,
    super.child,
  });

  final PixelGrid grid;
  final MsCorners corners;
  final Color? color;
  final Color? focusColor;
  final bool clip;
  final int lift;

  @override
  RenderMsSurface createRenderObject(BuildContext context) =>
      RenderMsSurface(grid, corners, color, focusColor, clip, lift);

  @override
  void updateRenderObject(BuildContext context, RenderMsSurface renderObject) =>
      renderObject._update(grid, corners, color, focusColor, clip, lift);
}

/// Render object of [MsSurface].
class RenderMsSurface extends RenderProxyBox {
  RenderMsSurface(this._grid, this._corners, this._color, this._focusColor, this._clip, this._lift);

  PixelGrid _grid;
  MsCorners _corners;
  Color? _color;
  Color? _focusColor;
  bool _clip;
  int _lift;

  /// Whole cells painted now, corner by corner.
  MsCorners get corners => _corners;

  /// Colour painted now, the overlay included.
  Color? get color => _color;

  /// Colour of the focus shape, null without focus.
  Color? get focusColor => _focusColor;

  void _update(PixelGrid g, MsCorners k, Color? c, Color? f, bool clip, int lift) {
    if (g == _grid &&
        k == _corners &&
        c == _color &&
        f == _focusColor &&
        clip == _clip &&
        lift == _lift) {
      return;
    }
    _grid = g;
    _corners = k;
    _color = c;
    _focusColor = f;
    _clip = clip;
    _lift = lift;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // the shape is built where it lands on the screen, on whole pixels
    final delta = localToGlobal(Offset.zero) - offset;
    Path at(MsCorners k, Rect r) =>
        SteppedBorder.corners(k, grid: _grid).getOuterPath(r.shift(delta)).shift(-delta);
    final rect = offset & size;
    final canvas = context.canvas;
    final focus = _focusColor;
    if (focus != null) {
      final u = _grid.unit;
      final outer = Rect.fromLTRB(
        rect.left - u,
        rect.top - u * (1 + _lift),
        rect.right + u,
        rect.bottom + u,
      );
      canvas.drawPath(
        at(_corners.grow(1), outer),
        Paint()
          ..color = focus
          ..isAntiAlias = false,
      );
    }
    final color = _color;
    final path = color != null || _clip ? at(_corners, rect) : null;
    if (color != null) {
      canvas.drawPath(
        path!,
        Paint()
          ..color = color
          ..isAntiAlias = false,
      );
    }
    if (child == null) return;
    if (_clip) {
      layer = context.pushClipPath(
        needsCompositing,
        Offset.zero,
        rect,
        path!,
        (context, _) => super.paint(context, offset),
        clipBehavior: Clip.hardEdge,
        oldLayer: layer as ClipPathLayer?,
      );
    } else {
      layer = null;
      super.paint(context, offset);
    }
  }
}
