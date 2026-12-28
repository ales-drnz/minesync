// Exports the app icon (the logo in the prato palette) in all the app formats:
// Windows ico, macOS AppIcon.appiconset and icns, PNG for Linux and the tray,
// favicon and web manifest icons, the splash of the web pages, SVG and PNG for
// the README.
//
//   dart run tool/export_icon.dart          writes the files
//   dart run tool/export_icon.dart --check  exits with 1 if a file is stale
//
// Every size is drawn from the shapes, never resampled. The rasteriser, PNG,
// ICO and ICNS are written by hand and compressed with the pure Dart deflate of
// package:archive (not the platform's zlib), so the bytes are the same at
// every run and on every machine.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZLibEncoderWeb;
import 'package:ms_ui/src/icons/logo_data.dart';

/// A square RGBA image to draw: the disc is [content] pixels wide, centred.
/// With [bleed] the colour of the disc reaches the edges.
typedef IconSpec = ({int size, int content, bool bleed});

IconSpec _full(int size) => (size: size, content: size, bleed: false);

/// macOS icons have a transparent margin; the small ones need every pixel.
IconSpec _macSpec(int size) =>
    size < 128 ? _full(size) : (size: size, content: size * 15 ~/ 16, bleed: false);

/// "Maskable" manifest icon: the blocks stay inside the safe zone, the circle
/// of radius 40 %.
IconSpec _maskable(int size) => (size: size, content: size, bleed: true);

const ico = [16, 20, 24, 32, 40, 48, 64, 128, 256];
const linux = [16, 24, 32, 48, 64, 128, 256, 512];
const mac = [16, 32, 64, 128, 256, 512, 1024];
const favicon = [16, 32, 48];

/// icns entries: type -> size (PNG entries only).
const icns = {
  'ic11': 32,
  'ic12': 64,
  'ic07': 128,
  'ic13': 256,
  'ic08': 256,
  'ic14': 512,
  'ic09': 512,
  'ic10': 1024,
};

// --- Drawing ---------------------------------------------------------------

/// Horizontal lines measured in each row of pixels.
const _lines = 16;

/// RGBA pixels of the logo for [spec].
Uint8List renderRgba(IconSpec spec) {
  final s = spec.size;
  final offset = (s - spec.content) / 2;
  final image = _Image(s);
  if (spec.bleed) {
    image.fill(msLogoPrato.disc, 0, s.toDouble(), (_) => [0, s.toDouble()]);
  } else {
    final r = spec.content / 2;
    image.fill(msLogoPrato.disc, offset, s - offset, (y) {
      final dy = y - s / 2;
      final dx = math.sqrt(math.max(0, r * r - dy * dy));
      return [s / 2 - dx, s / 2 + dx];
    });
  }
  for (final (:color, :grow, :points) in msLogoShapes(
    msLogoPrato,
    small: spec.content <= msLogoSmallMax,
  )) {
    final g = grow * spec.content;
    final p = [for (final (x, y) in points) (offset + x * spec.content, offset + y * spec.content)];
    final ys = [for (final (_, y) in p) y];
    image.fill(color, ys.reduce(math.min) - g, ys.reduce(math.max) + g, (y) => _span(p, g, y));
  }
  return image.bytes();
}

/// Start and end, at the height [y], of the convex figure [p] grown by [g]:
/// the outermost points of the circles round its corners and of its sides moved
/// out by [g].
List<double> _span(List<(double, double)> p, double g, double y) {
  final xs = <double>[];
  for (var i = 0; i < p.length; i++) {
    final (x0, y0) = p[i];
    final (x1, y1) = p[(i + 1) % p.length];
    final dy = y - y0;
    if (dy.abs() <= g) {
      final dx = math.sqrt(g * g - dy * dy);
      xs.addAll([x0 - dx, x0 + dx]);
    }
    final length = math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0));
    if (length == 0) continue;
    for (final side in [-g, g]) {
      final ox = (y1 - y0) / length * side, oy = (x0 - x1) / length * side;
      final from = y0 + oy, to = y1 + oy;
      if ((from <= y) != (to <= y)) xs.add(x0 + ox + (x1 - x0) * (y - from) / (to - from));
    }
  }
  return xs.isEmpty ? xs : [xs.reduce(math.min), xs.reduce(math.max)];
}

/// Colours painted one over the other, with smooth edges.
final class _Image {
  _Image(this.size) : _rgb = Float64List(size * size * 3), _alpha = Float64List(size * size);

  final int size;

  /// Multiplied by the alpha.
  final Float64List _rgb;
  final Float64List _alpha;

  /// Paints [argb] between [top] and [bottom], where [spans] gives the start
  /// and end of each stretch of the line at a height.
  void fill(int argb, double top, double bottom, List<double> Function(double y) spans) {
    final c = [(argb >> 16) & 0xff, (argb >> 8) & 0xff, argb & 0xff];
    final cover = Float64List(size);
    for (var row = math.max(0, top.floor()); row < math.min(size, bottom.ceil()); row++) {
      cover.fillRange(0, size, 0);
      for (var l = 0; l < _lines; l++) {
        final y = row + (l + .5) / _lines;
        if (y < top || y > bottom) continue;
        final xs = spans(y);
        for (var i = 0; i + 1 < xs.length; i += 2) {
          final x0 = math.max(0.0, xs[i]), x1 = math.min(size.toDouble(), xs[i + 1]);
          for (var x = x0.floor(); x < x1.ceil(); x++) {
            cover[x] += (math.min(x1, x + 1) - math.max(x0, x)) / _lines;
          }
        }
      }
      for (var x = 0; x < size; x++) {
        final a = math.min(1.0, cover[x]);
        if (a <= 0) continue;
        final i = row * size + x;
        _alpha[i] = a + _alpha[i] * (1 - a);
        for (var k = 0; k < 3; k++) {
          _rgb[i * 3 + k] = c[k] * a + _rgb[i * 3 + k] * (1 - a);
        }
      }
    }
  }

  Uint8List bytes() {
    final px = Uint8List(size * size * 4);
    for (var i = 0; i < size * size; i++) {
      final a = (_alpha[i] * 255).round();
      if (a == 0) continue;
      for (var k = 0; k < 3; k++) {
        px[i * 4 + k] = (_rgb[i * 3 + k] / _alpha[i]).round().clamp(0, 255);
      }
      px[i * 4 + 3] = a;
    }
    return px;
  }
}

String _rgbHex(int argb) => '#${(argb & 0xffffff).toRadixString(16).padLeft(6, '0')}';

/// The logo as SVG, 512 units wide.
String logoSvg({String attributes = ''}) {
  String n(double v) => (v * 512).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  String shape(MsLogoShape s) {
    final color = _rgbHex(s.color);
    if (s.points case [(final x, final y)]) {
      return '<circle cx="${n(x)}" cy="${n(y)}" r="${n(s.grow)}" fill="$color"/>';
    }
    final line = s.points.map((p) => '${n(p.$1)} ${n(p.$2)}').join('L');
    return '<path fill="$color" stroke="$color" stroke-width="${n(s.grow * 2)}" '
        'stroke-linecap="round" stroke-linejoin="round" '
        'd="M$line${s.points.length > 2 ? 'Z' : ''}"/>';
  }

  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512"$attributes>'
      '<circle cx="256" cy="256" r="256" fill="${_rgbHex(msLogoPrato.disc)}"/>'
      '${msLogoShapes(msLogoPrato).map(shape).join()}</svg>';
}

/// The page with the logo of its splash up to date.
String indexHtml(String current) {
  final logo = RegExp('<svg [^>]*class="logo".*?</svg>', dotAll: true);
  if (!logo.hasMatch(current)) throw StateError('index.html: no svg with class="logo"');
  return current.replaceFirst(logo, logoSvg(attributes: ' class="logo" aria-hidden="true"'));
}

// --- PNG -------------------------------------------------------------------

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xedb88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> bytes) {
  var c = 0xffffffff;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xff] ^ (c >> 8);
  }
  return c ^ 0xffffffff;
}

void _u32(BytesBuilder b, int v) =>
    b.add([(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff]);

void _chunk(BytesBuilder out, String type, List<int> data) {
  final body = [...ascii.encode(type), ...data];
  _u32(out, data.length);
  out.add(body);
  _u32(out, _crc32(body));
}

/// 8-bit RGBA PNG, "Sub" filter on every row (full runs become zeros).
Uint8List encodePng(Uint8List rgba, int size) {
  final raw = BytesBuilder(copy: false);
  final stride = size * 4;
  for (var y = 0; y < size; y++) {
    final row = Uint8List(stride + 1)..[0] = 1;
    for (var x = 0; x < stride; x++) {
      final left = x >= 4 ? rgba[y * stride + x - 4] : 0;
      row[x + 1] = (rgba[y * stride + x] - left) & 0xff;
    }
    raw.add(row);
  }
  final ihdr = BytesBuilder();
  _u32(ihdr, size);
  _u32(ihdr, size);
  ihdr.add([8, 6, 0, 0, 0]); // 8 bit, RGBA, deflate, adaptive filters, no interlace
  final out = BytesBuilder(copy: false)..add([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  _chunk(out, 'IHDR', ihdr.toBytes());
  _chunk(out, 'IDAT', const ZLibEncoderWeb().encodeBytes(raw.toBytes(), level: 9));
  _chunk(out, 'IEND', const []);
  return out.toBytes();
}

// --- ICO e ICNS ------------------------------------------------------------

void _le16(BytesBuilder b, int v) => b.add([v & 0xff, (v >> 8) & 0xff]);
void _le32(BytesBuilder b, int v) =>
    b.add([v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff]);

/// ICO with PNG entries (Windows Vista and later).
Uint8List encodeIco(List<(int, Uint8List)> pngs) {
  final b = BytesBuilder(copy: false);
  _le16(b, 0);
  _le16(b, 1); // icon
  _le16(b, pngs.length);
  var offset = 6 + 16 * pngs.length;
  for (final (size, png) in pngs) {
    b.add([size >= 256 ? 0 : size, size >= 256 ? 0 : size, 0, 0]);
    _le16(b, 1); // planes
    _le16(b, 32); // bits per pixel
    _le32(b, png.length);
    _le32(b, offset);
    offset += png.length;
  }
  for (final (_, png) in pngs) {
    b.add(png);
  }
  return b.toBytes();
}

/// ICNS with PNG entries only.
Uint8List encodeIcns(List<(String, Uint8List)> entries) {
  final body = BytesBuilder(copy: false);
  for (final (type, png) in entries) {
    body.add(ascii.encode(type));
    _u32(body, png.length + 8);
    body.add(png);
  }
  final b = BytesBuilder(copy: false)..add(ascii.encode('icns'));
  _u32(b, body.length + 8);
  b.add(body.toBytes());
  return b.toBytes();
}

// --- Manifest e Contents.json ------------------------------------------------

const _macContents = [
  (16, 1, 16),
  (16, 2, 32),
  (32, 1, 32),
  (32, 2, 64),
  (128, 1, 128),
  (128, 2, 256),
  (256, 1, 256),
  (256, 2, 512),
  (512, 1, 512),
  (512, 2, 1024),
];

/// Contents.json in Xcode's format.
String macContentsJson() {
  final images = [
    for (final (size, scale, file) in _macContents)
      '    {\n'
          '      "size" : "${size}x$size",\n'
          '      "idiom" : "mac",\n'
          '      "filename" : "app_icon_$file.png",\n'
          '      "scale" : "${scale}x"\n'
          '    }',
  ];
  return '{\n  "images" : [\n${images.join(',\n')}\n  ],\n'
      '  "info" : {\n    "version" : 1,\n    "author" : "xcode"\n  }\n}\n';
}

/// The web manifest with MineSync's name and colours (the rest stays as is).
String manifestJson(String current, String color) {
  final m = jsonDecode(current) as Map<String, Object?>;
  m
    ..['name'] = 'MineSync'
    ..['short_name'] = 'MineSync'
    ..['background_color'] = color
    ..['theme_color'] = color;
  return '${const JsonEncoder.withIndent('    ').convert(m)}\n';
}

// --- All the files ------------------------------------------------------------

/// Expected content of each file, by path relative to the repository
/// root. [msUi] is the packages/ms_ui folder.
Map<String, List<int>> renderAll(String msUi) {
  final tokens =
      jsonDecode(File('$msUi/tokens/tokens.json').readAsStringSync()) as Map<String, Object?>;
  final bgHex =
      ((tokens['colors']! as Map<String, Object?>)['prato-dark']!
              as Map<String, Object?>)['surface']!
          as String;

  final cache = <IconSpec, Uint8List>{};
  Uint8List png(IconSpec s) => cache.putIfAbsent(s, () => encodePng(renderRgba(s), s.size));

  const web = 'apps/hub_web/web';
  const appiconset = 'apps/desktop/macos/Runner/Assets.xcassets/AppIcon.appiconset';
  final manifest = File('$msUi/../../$web/manifest.json').readAsStringSync();
  final index = File('$msUi/../../$web/index.html').readAsStringSync();
  final windows = encodeIco([for (final s in ico) (s, png(_full(s)))]);
  return {
    'apps/desktop/windows/runner/resources/app_icon.ico': windows,
    'apps/desktop/assets/tray/tray.ico': windows,
    'apps/desktop/assets/tray/tray.png': png(_full(32)),
    for (final s in mac) '$appiconset/app_icon_$s.png': png(_macSpec(s)),
    '$appiconset/Contents.json': utf8.encode(macContentsJson()),
    'packages/ms_ui/assets/brand/MineSync.icns': encodeIcns([
      for (final MapEntry(:key, :value) in icns.entries) (key, png(_macSpec(value))),
    ]),
    for (final s in linux) 'packages/ms_ui/assets/brand/minesync-$s.png': png(_full(s)),
    '$web/favicon.png': png(_full(32)),
    '$web/favicon.ico': encodeIco([for (final s in favicon) (s, png(_full(s)))]),
    '$web/icons/Icon-192.png': png(_full(192)),
    '$web/icons/Icon-512.png': png(_full(512)),
    '$web/icons/Icon-maskable-192.png': png(_maskable(192)),
    '$web/icons/Icon-maskable-512.png': png(_maskable(512)),
    '$web/index.html': utf8.encode(indexHtml(index)),
    'packages/ms_ui/assets/brand/minesync.svg': utf8.encode('${logoSvg()}\n'),
    'imgs/minesync.png': png(_full(512)),
    '$web/manifest.json': utf8.encode(manifestJson(manifest, bgHex)),
  };
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void main(List<String> args) {
  final msUi = File(Platform.script.toFilePath()).parent.parent.path;
  final root = Directory('$msUi/../..').absolute.path;
  final check = args.contains('--check');
  var stale = 0;
  for (final MapEntry(key: path, value: bytes) in renderAll(msUi).entries) {
    final f = File('$root/$path');
    if (check) {
      if (!f.existsSync() || !_same(f.readAsBytesSync(), bytes)) {
        stderr.writeln('stale: $path');
        stale++;
      }
    } else {
      f
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes);
      stdout.writeln('${bytes.length.toString().padLeft(8)}  $path');
    }
  }
  if (stale > 0) {
    stderr.writeln('icons are stale: dart run tool/export_icon.dart');
    exit(1);
  }
}
