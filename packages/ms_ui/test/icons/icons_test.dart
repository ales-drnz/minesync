import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_ui/src/icons/icon_data.dart' show logoLayout;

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

  test('logo: drawings and scales as in the canvas', () {
    (int, int, int) l(int box, {int? content}) {
      final r = logoLayout(msLogoArt, box, content: content);
      return (r.art.width, r.scale, r.offset);
    }

    expect(l(16), (16, 1, 0));
    expect(l(20), (16, 1, 2));
    expect(l(24), (16, 1, 4));
    expect(l(32), (32, 1, 0));
    expect(l(40), (32, 1, 4));
    // from 32 up always the app icon drawing, never the enlarged 16
    expect(l(48), (32, 1, 8));
    expect(l(112), (32, 3, 8));
    expect(l(64), (64, 1, 0));
    expect(l(96), (32, 3, 0));
    expect(l(128), (64, 2, 0));
    expect(l(256), (64, 4, 0));
    expect(l(1024, content: 960), (64, 15, 32));
    expect(l(192, content: 168), (32, 5, 16));
    expect(l(8), (16, 1, -4));
    // Outline in the one-pixel rounded corner, light face inside.
    expect(msLogoArt.grid16.roleAt(0, 0), -1);
    expect(msLogoArt.grid16.roleAt(1, 0), 0);
    expect(msLogoArt.grid16.roleAt(1, 1), 1);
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

  test('exported PNG: logo pixels, whole enlargement', () {
    // 96 = grid 32 ×3: each cell is a 3 × 3 block of the same colour.
    final px = exporter.renderRgba((size: 96, content: null, maskable: false), background: 0);
    int at(int x, int y) {
      final i = (y * 96 + x) * 4;
      return (px[i + 3] << 24) | (px[i] << 16) | (px[i + 1] << 8) | px[i + 2];
    }

    for (var y = 0; y < 32; y++) {
      for (var x = 0; x < 32; x++) {
        final role = msLogoArt.grid32.roleAt(x, y);
        final want = role < 0 ? 0 : msLogoPrato.roles[role];
        for (var dy = 0; dy < 3; dy++) {
          for (var dx = 0; dx < 3; dx++) {
            expect(at(x * 3 + dx, y * 3 + dy), want, reason: '($x,$y)');
          }
        }
      }
    }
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
