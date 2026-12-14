// Original textures of ms.css (.ms-tex-grass/dirt/stone/wood/slate/
// amethyst/copper), block background (.ms-bg-blocks) and horizon strip
// (.ms-horizon). In CSS they are stepped gradients with semi-transparent
// colours; here each 2 design px cell is computed by compositing the layers
// into a solid colour, and equal neighbouring cells merge into rectangles.
// Result: only grid-aligned rectangles, no blending in the engine (pure
// pixels).
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../pixel/grid.dart';
import '../../pixel/render.dart';
import '../../theme.dart';
import '../../tokens.g.dart';

/// Direction of a striped layer (`linear-gradient` angles).
enum _Dir {
  /// 90deg: left to right.
  right,

  /// 0deg: bottom to top.
  up,

  /// 180deg: top to bottom.
  down,

  /// 45deg: up to the right.
  diagUp,

  /// -45deg: up to the left.
  diagLeft,
}

@immutable
class _Stop {
  const _Stop(this.from, this.to, this.color);
  final double from;
  final double to;
  final Color color;
}

/// Stepped gradient layer; null [period] = not repeated; [maxY] limits
/// the layer to the first rows (`background-size: 100% 16px`).
@immutable
class _Layer {
  const _Layer(this.dir, this.stops, {this.period, this.maxY});
  final _Dir dir;
  final List<_Stop> stops;
  final double? period;
  final double? maxY;

  Color? at(double x, double y, double w, double h) {
    if (maxY != null && y >= maxY!) return null;
    final lh = maxY ?? h;
    final double p;
    switch (dir) {
      case _Dir.right:
        p = x;
      case _Dir.up:
        p = lh - y;
      case _Dir.down:
        p = y;
      case _Dir.diagUp || _Dir.diagLeft:
        // CSS gradient line: direction (sin θ, −cos θ), length
        // |w sin θ| + |h cos θ|, centred on the box
        final s = dir == _Dir.diagUp ? math.sqrt1_2 : -math.sqrt1_2;
        const k = math.sqrt1_2;
        final len = (w * s).abs() + (lh * k).abs();
        p = (x - w / 2) * s - (y - lh / 2) * k + len / 2;
    }
    var q = p;
    if (period != null) {
      q = p % period!;
      if (q < 0) q += period!;
    }
    for (final st in stops) {
      if (q >= st.from && q < st.to) return st.color;
    }
    return null;
  }
}

/// Pixel pattern: base colour and layers (the first is on top, as in
/// `background-image`). Drawn in cells of 2 design px.
@immutable
class MsPattern {
  const MsPattern._(this._base, this._layers, this._key);

  final Color? _base;
  final List<_Layer> _layers;
  final Object _key;

  /// Texture [kind] (fixed colours, same in all schemes).
  factory MsPattern.texture(MsTextureKind kind) => switch (kind) {
    MsTextureKind.dirt => MsPattern._(const Color(0xFF6B4A2E), _dirt, kind),
    MsTextureKind.grass => MsPattern._(const Color(0xFF6B4A2E), [
      const _Layer(_Dir.down, [_Stop(0, 4, Color(0xFF7CCF4A)), _Stop(4, 12, Color(0xFF5FAE35))]),
      const _Layer(
        _Dir.right,
        [
          _Stop(0, 4, Color(0xFF5FAE35)),
          _Stop(8, 12, Color(0xFF4C9A2A)),
          _Stop(12, 16, Color(0xFF5FAE35)),
        ],
        period: 24,
        maxY: 16,
      ),
      ..._dirt,
    ], kind),
    MsTextureKind.stone => MsPattern._(const Color(0xFF6F747A), const [
      _Layer(_Dir.right, [
        _Stop(0, 4, Color(0x33000000)),
        _Stop(16, 20, Color(0x1AFFFFFF)),
      ], period: 36),
      _Layer(_Dir.up, [
        _Stop(0, 4, Color(0x14FFFFFF)),
        _Stop(12, 16, Color(0x2E000000)),
      ], period: 28),
    ], kind),
    MsTextureKind.wood => MsPattern._(const Color(0xFF9A6B3C), const [
      _Layer(_Dir.up, [_Stop(0, 4, Color(0xFF6E4724))], period: 16),
      _Layer(_Dir.right, [_Stop(28, 32, Color(0xFF6E4724))], period: 64),
      _Layer(_Dir.right, [
        _Stop(0, 8, Color(0x1FFFDCAA)),
        _Stop(12, 20, Color(0x1A000000)),
      ], period: 24),
    ], kind),
    MsTextureKind.slate => MsPattern._(const Color(0xFF2B3244), const [
      _Layer(_Dir.up, [_Stop(0, 4, Color(0xFF1B2030))], period: 20),
      _Layer(_Dir.right, [
        _Stop(0, 12, Color(0x1AA0B4E6)),
        _Stop(16, 20, Color(0x33000000)),
      ], period: 40),
    ], kind),
    MsTextureKind.amethyst => MsPattern._(const Color(0xFF6D4FC2), const [
      _Layer(_Dir.diagUp, [_Stop(0, 4, Color(0x2EFFFFFF))], period: 12),
      _Layer(_Dir.diagLeft, [_Stop(0, 4, Color(0x4714083C))], period: 16),
    ], kind),
    MsTextureKind.copper => MsPattern._(const Color(0xFFB8693A), const [
      _Layer(_Dir.right, [
        _Stop(0, 4, Color(0x595AC8AA)),
        _Stop(20, 24, Color(0x2EFFD2AA)),
      ], period: 32),
      _Layer(_Dir.up, [_Stop(0, 4, Color(0x24000000))], period: 16),
    ], kind),
  };

  /// Block page background (`.ms-bg-blocks`) on the colours of [c].
  factory MsPattern.blocks(MsColors c) => MsPattern._(
    c.bg,
    [
      _Layer(_Dir.right, [
        _Stop(0, 4, c.texA),
        _Stop(20, 24, c.texB),
        _Stop(44, 48, c.texA),
      ], period: 64),
      _Layer(_Dir.up, [
        _Stop(0, 4, c.texB),
        _Stop(28, 32, c.texA),
        _Stop(52, 56, c.texB),
      ], period: 64),
    ],
    ('blocks', c),
  );

  /// Horizon strip (`.ms-horizon`): grass on earth (prato) or accent
  /// crystal on slate (abisso).
  factory MsPattern.horizon(MsColors c, MsPalette palette) => switch (palette) {
    MsPalette.prato => const MsPattern._(null, [
      _Layer(_Dir.down, [_Stop(0, 4, Color(0xFF7CCF4A)), _Stop(4, 8, Color(0xFF5FAE35))]),
      _Layer(_Dir.right, [_Stop(4, 8, Color(0xFF5FAE35))], period: 20, maxY: 12),
      _Layer(_Dir.right, [
        _Stop(0, 12, Color(0xFF6B4A2E)),
        _Stop(12, 16, Color(0xFF5A3D24)),
      ], period: 16),
    ], 'horizon-prato'),
    MsPalette.abisso => MsPattern._(
      null,
      [
        _Layer(_Dir.down, [_Stop(0, 4, c.accent), _Stop(4, 8, c.accentLo)]),
        const _Layer(_Dir.right, [
          _Stop(0, 12, Color(0xFF2B3244)),
          _Stop(12, 16, Color(0xFF1B2030)),
        ], period: 16),
      ],
      ('horizon-abisso', c.accent, c.accentLo),
    ),
  };

  static const _dirt = [
    _Layer(_Dir.right, [
      _Stop(0, 4, Color(0x38000000)),
      _Stop(12, 16, Color(0x1AFFE6BE)),
    ], period: 28),
    _Layer(_Dir.up, [_Stop(0, 4, Color(0x29000000)), _Stop(20, 24, Color(0x14FFE6BE))], period: 36),
  ];

  /// Solid colour (or null = transparent) of the cell centred at (x, y) in
  /// a [w]×[h] box, in design px.
  Color? colorAt(double x, double y, double w, double h) {
    var col = _base;
    for (var i = _layers.length - 1; i >= 0; i--) {
      final l = _layers[i].at(x, y, w, h);
      if (l == null) continue;
      col = col == null ? l : Color.alphaBlend(l, col);
    }
    return col;
  }

  /// Rectangles (in design px) that make up the pattern over [w]×[h].
  List<(double, double, double, double, Color)> rects(double w, double h) {
    final cw = (w / 2).floor();
    final ch = (h / 2).floor();
    final out = <(double, double, double, double, Color)>[];
    List<(int, int, Color?)> runs(int row) {
      final r = <(int, int, Color?)>[];
      Color? cur;
      var start = 0;
      for (var x = 0; x < cw; x++) {
        final col = colorAt(x * 2 + 1, row * 2 + 1, w, h);
        if (x == 0) {
          cur = col;
        } else if (col != cur) {
          r.add((start, x, cur));
          start = x;
          cur = col;
        }
      }
      if (cw > 0) r.add((start, cw, cur));
      return r;
    }

    bool same(List<(int, int, Color?)> a, List<(int, int, Color?)> b) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }

    var y = 0;
    while (y < ch) {
      final r = runs(y);
      var y2 = y + 1;
      while (y2 < ch && same(runs(y2), r)) {
        y2++;
      }
      for (final (x0, x1, col) in r) {
        if (col != null) out.add((x0 * 2.0, y * 2.0, (x1 - x0) * 2.0, (y2 - y) * 2.0, col));
      }
      y = y2;
    }
    return out;
  }

  /// Set of colours used over [w]×[h] (for purity checks).
  Set<Color> colorsFor(double w, double h) => {for (final r in rects(w, h)) r.$5};

  @override
  bool operator ==(Object other) => other is MsPattern && other._key == _key;

  @override
  int get hashCode => _key.hashCode;
}

/// Canvas texture.
enum MsTextureKind { grass, dirt, stone, wood, slate, amethyst, copper }

/// Box filled by an [MsPattern], with an optional child on top.
/// Without a child and without sizes it fills all the available space.
/// Sizes rounded down to the unit; pattern anchored to the origin aligned
/// to the physical pixel. Decorative: excluded from semantics.
class MsPatternBox extends SingleChildRenderObjectWidget {
  const MsPatternBox({super.key, required this.pattern, this.width, this.height, super.child});

  final MsPattern pattern;

  /// Sizes in design px (optional).
  final double? width;
  final double? height;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPattern(PixelScope.of(context), pattern, width, height);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderPattern)
      ..grid = PixelScope.of(context)
      ..pattern = pattern
      ..fixedWidth = width
      ..fixedHeight = height;
  }
}

class _RenderPattern extends RenderProxyBox {
  _RenderPattern(this._grid, this._pattern, this._w, this._h);

  PixelGrid _grid;
  set grid(PixelGrid v) {
    if (v == _grid) return;
    _grid = v;
    _cache = null;
    markNeedsLayout();
  }

  MsPattern _pattern;
  set pattern(MsPattern v) {
    if (v == _pattern) return;
    _pattern = v;
    _cache = null;
    markNeedsPaint();
  }

  double? _w;
  set fixedWidth(double? v) {
    if (v == _w) return;
    _w = v;
    markNeedsLayout();
  }

  double? _h;
  set fixedHeight(double? v) {
    if (v == _h) return;
    _h = v;
    markNeedsLayout();
  }

  (double, double, List<(double, double, double, double, Color)>)? _cache;

  double _floor(double logical) => (logical / _grid.unit + 1e-6).floorToDouble() * _grid.unit;

  @override
  void performLayout() {
    final g = _grid;
    BoxConstraints inner = constraints;
    if (_w != null) inner = inner.tighten(width: g.d(_w!));
    if (_h != null) inner = inner.tighten(height: g.d(_h!));
    Size s;
    if (child != null) {
      child!.layout(inner, parentUsesSize: true);
      s = child!.size;
    } else {
      s = Size(
        inner.hasBoundedWidth ? inner.maxWidth : inner.minWidth,
        inner.hasBoundedHeight ? inner.maxHeight : inner.minHeight,
      );
    }
    size = constraints.constrain(Size(_floor(s.width), _floor(s.height)));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final g = _grid;
    final w = size.width / g.unit * 2;
    final h = size.height / g.unit * 2;
    var cache = _cache;
    if (cache == null || cache.$1 != w || cache.$2 != h) {
      cache = _cache = (w, h, _pattern.rects(w, h));
    }
    final c = PixelCanvas(context.canvas, g, offset + pixelSnapDelta(this, g));
    for (final (x, y, rw, rh, col) in cache.$3) {
      c.rect(x, y, rw, rh, col);
    }
    super.paint(context, offset);
  }
}

/// Original texture (`.ms-tex-*`): decorative only, never text on top.
class MsTexture extends StatelessWidget {
  const MsTexture(this.kind, {super.key, this.width, this.height});

  final MsTextureKind kind;

  /// Sizes in design px; without, it fills the available space.
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: MsPatternBox(pattern: MsPattern.texture(kind), width: width, height: height),
  );
}

/// Block page background (`.ms-bg-blocks`) behind [child].
class MsBlocksBackground extends StatelessWidget {
  const MsBlocksBackground({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) =>
      MsPatternBox(pattern: MsPattern.blocks(MsTheme.colorsOf(context)), child: child);
}

/// Decorative "horizon" strip (`.ms-horizon`) 16 px high, as wide as the
/// parent; follows the theme palette.
class MsHorizon extends StatelessWidget {
  const MsHorizon({super.key});

  @override
  Widget build(BuildContext context) {
    final t = MsTheme.of(context);
    return ExcludeSemantics(
      child: MsPatternBox(pattern: MsPattern.horizon(t.colors, t.palette), height: 16),
    );
  }
}
