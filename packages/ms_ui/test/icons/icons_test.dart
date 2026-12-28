import 'dart:io';
import 'dart:math' as math;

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

  test('logo: the blocks stand out in every palette, the ring lies between', () {
    double light(int c) => Color(c).computeLuminance() + .05;
    for (final p in [msLogoPrato, msLogoAbisso, msLogoCrimson]) {
      final name = '0x${p.disc.toRadixString(16)}';
      expect(light(p.mark) / light(p.disc), greaterThan(4.5), reason: name);
      expect(light(p.mark) / light(p.ring), greaterThan(1.8), reason: name);
      expect(light(p.ring) / light(p.disc), greaterThan(1.8), reason: name);
    }
  });

  test('logo: the same after a third of a turn, inside the safe circle', () {
    for (final small in [false, true]) {
      final shapes = msLogoShapes(msLogoPrato, small: small);
      final corners = [
        for (final s in shapes)
          for (final (x, y) in s.points) (s.color, s.grow, Offset(x - .5, y - .5)),
      ];
      for (final (color, grow, o) in corners) {
        if (color == msLogoPrato.mark) expect(o.distance + grow, lessThan(small ? .402 : .4));
        final turned = Offset.fromDirection(o.direction + math.pi * 2 / 3, o.distance);
        expect(
          corners.any((c) => c.$1 == color && c.$2 == grow && (c.$3 - turned).distance < 1e-9),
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
    expect(at(px, 256, 128, 50), msLogoPrato.mark); // a small block
    expect(at(px, 256, 128, 100), msLogoPrato.mark); // the top of the large one
    expect(at(px, 256, 128, 150), msLogoPrato.disc); // one of its edges
    expect(at(px, 256, 128, 205), msLogoPrato.ring);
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
