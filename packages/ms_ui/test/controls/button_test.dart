import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

import '../support/golden.dart';
import 'support.dart';

void _noop() {}

/// States of the canvas matrix: normal, hover, pressed, focus,
/// disabled, loading.
const _states = <(MsStates?, bool disabled, bool loading)>[
  (null, false, false),
  (MsStates.hover, false, false),
  (MsStates(hovered: true, pressed: true), false, false),
  (MsStates.focus, false, false),
  (null, true, false),
  (null, false, true),
];

Widget _matrix() => Builder(
  builder: (context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final v in MsButtonVariant.values) ...[
        row(context, [
          for (final (s, disabled, loading) in _states)
            MsButton(
              label: loading ? 'Carico' : 'Carica',
              icon: const TestIcon(),
              variant: v,
              loading: loading,
              onPressed: disabled ? null : _noop,
              forcedStates: s,
            ),
        ]),
        const PixelGap(0, 12),
      ],
      row(context, [
        const MsButton(label: 'Salva ora', size: MsButtonSize.sm, onPressed: _noop),
        const MsButton(
          label: 'Riavvia',
          size: MsButtonSize.sm,
          variant: MsButtonVariant.primary,
          onPressed: _noop,
        ),
        const MsButton(
          label: 'Connetti',
          size: MsButtonSize.lg,
          variant: MsButtonVariant.primary,
          icon: TestIcon(),
          onPressed: _noop,
        ),
        const MsButton(label: 'Non ora', size: MsButtonSize.lg, onPressed: _noop),
      ]),
      const PixelGap(0, 12),
      SizedBox(
        width: PixelScope.of(context).d(400),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MsButton(
              label: 'Usa la versione dell\'hub',
              variant: MsButtonVariant.primary,
              block: true,
              onPressed: _noop,
            ),
            MsButton(
              label: 'Scarica dall\'hub',
              icon: TestIcon(),
              block: true,
              trailing: MsKbd('D'),
              onPressed: _noop,
            ),
          ],
        ),
      ),
      const PixelGap(0, 12),
      row(context, [
        const MsButton.play(
          label: 'Gioca',
          subtitle: 'pronto in pochi secondi',
          icon: TestIcon(),
          onPressed: _noop,
        ),
      ]),
    ],
  ),
);

/// Geometry and Silkscreen only: icons and GIOCA, no vector text.
Widget _geometry() => Builder(
  builder: (context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final v in MsButtonVariant.values) ...[
        row(context, [
          for (final (s, disabled, loading) in _states)
            MsButton.icon(
              icon: const TestIcon(),
              semanticLabel: 'Copia',
              variant: v,
              loading: loading,
              onPressed: disabled ? null : _noop,
              forcedStates: s,
            ),
          MsButton.icon(
            icon: const TestIcon(),
            semanticLabel: 'Copia',
            size: MsButtonSize.sm,
            variant: v,
            onPressed: _noop,
          ),
        ]),
        const PixelGap(0, 8),
      ],
      for (final pair in [_states.sublist(0, 3), _states.sublist(3)]) ...[
        row(context, [
          for (final (s, disabled, loading) in pair)
            MsButton.play(
              label: loading ? 'Sincronizzo' : (disabled ? 'alice gioca' : 'Gioca'),
              icon: const TestIcon(),
              loading: loading,
              onPressed: disabled ? null : _noop,
              forcedStates: s,
            ),
        ], gap: 24),
        const PixelGap(0, 16),
      ],
    ],
  ),
);

void main() {
  setUpAll(loadMsFonts);

  group('golden', () {
    testWidgets('matrix prato dark', (t) async {
      await expectControlGoldens(t, 'button_matrix', _matrix());
    });
    testWidgets('matrix prato light', (t) async {
      await expectControlGoldens(
        t,
        'button_matrix_prato_light',
        _matrix(),
        theme: pratoLightTheme,
        dprs: const [1.0],
      );
    });
    testWidgets('matrix abisso dark', (t) async {
      await expectControlGoldens(
        t,
        'button_matrix_abisso_dark',
        _matrix(),
        theme: abissoDarkTheme,
        dprs: const [1.0],
      );
    });
    testWidgets('pure geometry (icons, GIOCA)', (t) async {
      await expectControlGoldens(t, 'button_geometry', _geometry(), pure: true);
    });
    testWidgets('pure geometry prato light', (t) async {
      await expectControlGoldens(
        t,
        'button_geometry_prato_light',
        _geometry(),
        theme: pratoLightTheme,
        pure: true,
        dprs: const [1.0, 1.5],
      );
    });
    testWidgets('pure geometry abisso dark (crystals)', (t) async {
      await expectControlGoldens(
        t,
        'button_geometry_abisso_dark',
        _geometry(),
        theme: abissoDarkTheme,
        pure: true,
        dprs: const [1.0, 1.5],
      );
    });
  });

  group('behaviour', () {
    testWidgets('tap calls onPressed; disabled does not', (t) async {
      var n = 0;
      await t.pumpWidget(
        host(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MsButton(label: 'Carica', onPressed: () => n++),
              const MsButton(label: 'Spento', onPressed: null),
            ],
          ),
        ),
      );
      await t.tap(find.bySemanticsLabel('Carica'));
      await t.pumpAndSettle();
      expect(n, greaterThanOrEqualTo(1));
      final before = n;
      await t.tap(find.bySemanticsLabel('Spento'), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(n, before);
    });

    testWidgets('Tab focuses, Enter and Space activate', (t) async {
      var n = 0;
      await t.pumpWidget(host(MsButton(label: 'Carica', onPressed: () => n++)));
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(n, 2);
    });

    testWidgets('disabled does not receive focus', (t) async {
      final node = FocusNode();
      addTearDown(node.dispose);
      await t.pumpWidget(host(MsButton(label: 'X', onPressed: null, focusNode: node)));
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      expect(node.hasFocus, isFalse);
    });

    testWidgets('loading: focusable but not activatable', (t) async {
      var n = 0;
      final node = FocusNode();
      addTearDown(node.dispose);
      await t.pumpWidget(
        host(MsButton(label: 'Carico', loading: true, focusNode: node, onPressed: () => n++)),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      expect(node.hasFocus, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.tap(find.bySemanticsLabel('Carico'));
      await t.pump();
      expect(n, 0);
    });

    testWidgets('semantics: button with label, enabled or not', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(
        host(
          const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MsButton.icon(icon: TestIcon(), semanticLabel: 'Copia', onPressed: _noop),
              MsButton.play(label: 'Gioca', subtitle: 'pronto', onPressed: null),
            ],
          ),
        ),
      );
      expect(
        t.getSemantics(find.bySemanticsLabel('Copia')),
        matchesSemantics(
          label: 'Copia',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      expect(
        t.getSemantics(find.bySemanticsLabel('Gioca, pronto')),
        matchesSemantics(label: 'Gioca, pronto', isButton: true, hasEnabledState: true),
      );
      h.dispose();
    });

    testWidgets('44 px minimum target and 2 px press', (t) async {
      await t.pumpWidget(host(const MsButton(label: 'Ok', onPressed: _noop)));
      final g = PixelGrid.forDpr(t.view.devicePixelRatio);
      final box = t.renderObject<RenderBox>(find.byType(PixelFrame));
      // outer box = 44 + margins 2/2 and 2/8
      expect(box.size.height, g.d(44 + 10));
      expect(box.size.width, greaterThanOrEqualTo(g.d(48)));
      final gesture = await t.startGesture(t.getCenter(find.byType(PixelFrame)));
      await t.pumpAndSettle();
      int shift() => t.widget<PixelFrame>(find.byType(PixelFrame)).childShiftPhys;
      expect(shift(), g.unitPx);
      await gesture.up();
      await t.pumpAndSettle();
      expect(shift(), 0);
    });

    testWidgets('reduced motion: immediate press', (t) async {
      await t.pumpWidget(
        host(
          const MsButton(label: 'Ok', onPressed: _noop),
          theme: const MsThemeData(reducedMotion: true),
        ),
      );
      final gesture = await t.startGesture(t.getCenter(find.byType(PixelFrame)));
      await t.pump();
      expect(
        t.widget<PixelFrame>(find.byType(PixelFrame)).childShiftPhys,
        PixelGrid.forDpr(t.view.devicePixelRatio).unitPx,
      );
      await gesture.up();
      await t.pump();
    });
  });
}
