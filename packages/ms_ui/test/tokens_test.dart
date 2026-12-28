// The tokens: in step with their source, and the contrast of every pair of
// colours that is used together, in the four looks.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support/golden.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  test('tokens.g.dart is in step with tokens.json', () {
    final r = Process.runSync('dart', ['run', 'tool/gen_tokens.dart', '--check']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  });

  for (final MapEntry(key: look, value: theme) in looks.entries) {
    final c = theme.colors;
    void between(String what, Color a, Color b, double least, [double most = 21]) =>
        expect(_contrast(a, b), inInclusiveRange(least, most), reason: '$look: $what');

    test('$look: text is at least 4.5 on every surface it is on', () {
      final surfaces = {
        'surface': c.surface,
        'container': c.surfaceContainer,
        'high': c.surfaceContainerHigh,
        'highest': c.surfaceContainerHighest,
      };
      for (final MapEntry(:key, :value) in surfaces.entries) {
        between('ink on $key', c.onSurface, value, 4.5);
        between('second line on $key', c.onSurfaceVariant, value, 4.5);
        between('ink on $key, pressed', c.onSurface, msBlend(c.onSurface, .12, value), 4.5);
      }
      for (final tone in MsTone.values) {
        final t = MsSlabColors.of(c, tone);
        between('$tone slab', t.ink, t.slab, 4.5);
        between('$tone accent', t.onAccent, t.accent, 4.5);
        between('$tone relief', t.ink, t.relief, 4.5);
        between('$tone tonal button', t.ink, t.tonal, 4.5);
      }
      between('primary', c.onPrimary, c.primary, 4.5);
      between('danger', c.onError, c.error, 4.5);
      between('chosen', c.onChosen, c.chosen, 4.5);
      between('chosen row', c.onSecondaryContainer, c.secondaryContainer, 4.5);
      between('inverse', c.inverseOnSurface, c.inverseSurface, 4.5);
      between('inverse primary', c.onInversePrimary, c.inversePrimary, 4.5);
      between('error text', c.error, c.surface, 4.5);
      between('error text in a dialog', c.error, c.surfaceContainerHigh, 4.5);
      for (final (kind, ink, bg) in [
        ('text', c.conText, c.conBg),
        ('info', c.conInfo, c.conBg),
        ('warn', c.conWarn, c.conBg),
        ('error', c.conErr, c.conBg),
        ('join', c.conJoin, c.conBg),
        ('ok', c.conOk, c.conBg),
        ('command', c.conCmd, c.conBg),
        ('dim', c.conDim, c.conBg),
      ]) {
        between('console $kind', ink, bg, 4.5);
      }
    });

    test('$look: controls stand out as section 3 says', () {
      between('primary on the page', c.primary, c.surface, 4.2);
      between('danger on the page', c.error, c.surface, 4.2);
      between('danger in a dialog', c.error, c.surfaceContainerHigh, 4.2);
      between('chosen segment', c.chosen, c.surface, 4.3);
      between('switch off, slider at rest', c.outline, c.surface, 3.3);
      between('switch off on a row', c.outline, c.surfaceContainer, 3);
      between('line of a field', c.outline, c.surface, 3.3);
      between('apply in the change bar', c.inversePrimary, c.inverseSurface, 4.5);
      between('icons in rows', c.onSurfaceVariant, c.surfaceContainerHighest, 4.3);
      between('tonal button', c.surfaceContainerHighest, c.surface, 1.2, 1.6);
      between('segment not chosen', c.surfaceContainerHigh, c.surface, 1.1, 1.4);
      between('chosen in navigation', c.secondaryContainer, c.surfaceContainer, 1.1, 1.9);
      for (final tone in MsTone.values) {
        final t = MsSlabColors.of(c, tone);
        between('tonal on $tone', t.tonal, t.slab, 1.27, 1.51);
        between('focus on $tone', c.onSurface, c.surface, 3);
      }
    });
  }
}
