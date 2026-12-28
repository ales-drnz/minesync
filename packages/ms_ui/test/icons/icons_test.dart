import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_ui/src/icons/logo_data.dart' show msLogoShapes;

import '../../tool/export_icon.dart' as exporter;
import '../support/golden.dart';

String get _dart =>
    Platform.resolvedExecutable.contains('flutter') ? 'dart' : Platform.resolvedExecutable;

void main() {
  test('icons.g.dart in sync with icons.json', () {
    final r = Process.runSync(_dart, ['run', 'tool/gen_icons.dart', '--check']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  });

  test('icons: unique names, 8 × 8, none empty', () {
    final names = {for (final i in MsIcons.values) i.name};
    expect(names.length, MsIcons.values.length);
    expect(MsIcons.values.length, 55);
    for (final i in MsIcons.values) {
      expect((i.width, i.height), (8, 8), reason: i.name);
      expect(i.runs, isNotEmpty, reason: i.name);
      for (var k = 0; k < i.runs.length; k += 3) {
        expect(i.runs[k] + i.runs[k + 2], lessThanOrEqualTo(8), reason: i.name);
        expect(i.runs[k + 1], lessThan(8), reason: i.name);
      }
    }
    expect(MsIcons.play.filled(1, 0), isTrue);
    expect(MsIcons.play.filled(2, 0), isFalse);
  });

  test('logo: arrows and block stand out in every palette', () {
    double contrast(int a, int b) {
      final x = Color(a).computeLuminance() + .05, y = Color(b).computeLuminance() + .05;
      return x > y ? x / y : y / x;
    }

    for (final p in [msLogoPrato, msLogoAbisso, msLogoCrimson]) {
      final name = '0x${p.disc.toRadixString(16)}';
      expect(contrast(p.up, p.left), greaterThan(4.5), reason: name);
      expect(contrast(p.down, p.right), greaterThanOrEqualTo(3), reason: name);
      expect(contrast(p.left, p.disc), greaterThanOrEqualTo(3), reason: name);
      expect(contrast(p.right, p.disc), greaterThanOrEqualTo(3), reason: name);
      expect(
        Color(p.down).computeLuminance(),
        greaterThan(Color(p.up).computeLuminance()),
        reason: name,
      );
    }
  });

  test('logo: symmetrical, and the block stays inside its circle', () {
    for (final small in [false, true]) {
      final shapes = msLogoShapes(msLogoPrato, small: small);
      expect(shapes, hasLength(5));
      for (final (x, y) in shapes.first.points) {
        final r = Offset(x - .5, y - .5).distance;
        expect(r, lessThan(small ? .4454 : .3986));
        // the outline has a point mirrored in the centre for each point
        expect(
          shapes.first.points.any(
            (q) => (q.$1 + x - 1).abs() < 1e-9 && (q.$2 + y - 1).abs() < 1e-9,
          ),
          isTrue,
        );
      }
    }
  });

  test('export: deterministic and equal to the versioned files', () {
    final a = exporter.renderAll(Directory.current.path);
    final b = exporter.renderAll(Directory.current.path);
    expect(a.keys, b.keys);
    for (final k in a.keys) {
      expect(a[k], b[k], reason: k);
    }
    for (final path in [
      'packages/ms_ui/assets/brand/minesync-16.png',
      'packages/ms_ui/assets/brand/minesync-256.png',
      'apps/desktop/windows/runner/resources/app_icon.ico',
      'apps/hub_web/web/icons/Icon-maskable-192.png',
    ]) {
      expect(File('../../$path').readAsBytesSync(), a[path], reason: path);
    }
  });

  test('export --check: all files up to date', () {
    final r = Process.runSync(_dart, ['run', 'tool/export_icon.dart', '--check']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  });

  test('exported PNG: transparent corners, flat colours, bleed to the edges', () {
    int at(List<int> px, int size, int x, int y) {
      final i = (y * size + x) * 4;
      return (px[i + 3] << 24) | (px[i] << 16) | (px[i + 1] << 8) | px[i + 2];
    }

    final px = exporter.renderRgba((size: 256, content: 256, bleed: false));
    expect(at(px, 256, 0, 0), 0);
    expect(at(px, 256, 128, 4), msLogoPrato.disc);
    expect(at(px, 256, 128, 90), msLogoPrato.top);
    expect(at(px, 256, 86, 140), msLogoPrato.up);
    expect(at(px, 256, 171, 140), msLogoPrato.down);
    final full = exporter.renderRgba((size: 192, content: 192, bleed: true));
    expect(at(full, 192, 0, 0), msLogoPrato.disc);
    expect(at(full, 192, 191, 191), msLogoPrato.disc);
  });

  testWidgets('MsIcon: silent without a label, in the colour around it', (t) async {
    final handle = t.ensureSemantics();
    await show(
      t,
      const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MsIcon(MsIcons.play),
          MsIcon(MsIcons.stop, semanticLabel: 'Stop'),
        ],
      ),
    );
    expect(find.bySemanticsLabel('Stop'), findsOneWidget);
    expect(t.getSize(find.byType(MsIcon).first), const Size(24, 24));
    expect((await pixels(t)).colors, {
      pratoDark.surface.toARGB32(),
      pratoDark.onSurface.toARGB32(),
    });
    handle.dispose();
  });
}
