// Rows with an icon (MsIconRow, MsSettingRow), label/value rows
// (MsKeyRow, MsKeyList), compact variants and symmetric footer margins.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support.dart';

const _a = Key('a');
const _b = Key('b');
const _c = Key('c');

/// Box [width] logical px wide (at dpr 1, 2 design px per unit).
Widget _box(double width, Widget child) => host(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: width, child: child),
  ),
);

/// No text with a line limit or with an ellipsis.
void _expectNoEllipsis(WidgetTester t) {
  for (final r in t.widgetList<RichText>(find.byType(RichText))) {
    expect(r.maxLines, isNull, reason: r.text.toPlainText());
    expect(r.overflow, isNot(TextOverflow.ellipsis), reason: r.text.toPlainText());
  }
}

void _noop() {}

void main() {
  setUpAll(loadMsFonts);

  testWidgets('golden: icon rows, settings and key/value', (t) async {
    await displayGoldens(
      t,
      'rows',
      () => SizedBox(
        width: 620,
        child: MsStack(
          gap: 12,
          children: [
            const MsPanel(
              child: MsStack(
                gap: 16,
                children: [
                  MsIconRow(
                    icon: MsIcon(MsIcons.java),
                    tone: MsTextTone.ok,
                    title: 'Java 21',
                    titleTrail: [MsPill('Pronto', tone: MsStatusTone.ok)],
                    description: 'Serve per avviare il server, installato da MineSync.',
                    control: MsButton(label: 'Verifica', size: MsButtonSize.sm, onPressed: _noop),
                  ),
                  MsIconRow(
                    icon: MsIcon(MsIcons.disk),
                    title: 'Spazio su disco',
                    description: 'Almeno 4 GB liberi nella cartella dei dati.',
                  ),
                ],
              ),
            ),
            MsPanel(
              child: MsSettingList(
                children: [
                  const MsSettingRow(
                    icon: MsIcon(MsIcons.folder),
                    title: 'Cartella del gioco',
                    description: 'Dove si trovano i mondi',
                    value: MsText('/home/alice/.minecraft/saves/server-di-prova'),
                    control: MsButton(label: 'Cambia', size: MsButtonSize.sm, onPressed: _noop),
                  ),
                  MsSettingRow(
                    icon: const MsIcon(MsIcons.signal),
                    tone: MsTextTone.info,
                    title: 'Notifiche',
                    control: MsSwitch(value: true, onChanged: (_) {}),
                  ),
                ],
              ),
            ),
            const MsPanel(
              child: MsKeyList(
                children: [
                  MsKeyRow(
                    label: 'Cartella dati',
                    hint: 'Backup e mondi',
                    source: 'MINESYNC_DATA',
                    sourceLabel: 'impostato all\'avvio',
                    child: MsText('/var/lib/minesync'),
                  ),
                  MsKeyRow(
                    label: 'Stato',
                    child: MsRow(
                      gap: 8,
                      children: [
                        MsPill('Sola lettura', icon: MsIcon(MsIcons.lock)),
                        MsChip('1.21.4'),
                        MsLock(label: 'Libero'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      size: const Size(640, 720),
    );
  });

  group('MsKeyRow', () {
    Widget row({String label = 'Cartella dati', double width = 800}) => _box(
      width,
      MsKeyRow(
        key: _a,
        label: label,
        child: const SizedBox(key: _b, width: 40, height: 24),
      ),
    );

    testWidgets('label column: 30 % of the row, between 180 and 280', (t) async {
      for (final (w, expected) in const [(600.0, 180.0), (700.0, 210.0), (790.0, 237.0)]) {
        await t.pumpWidget(row(width: w));
        final g = PixelScope.of(t.element(find.byKey(_a)));
        final dx = t.getTopLeft(find.byKey(_b)).dx - t.getTopLeft(find.byKey(_a)).dx;
        expect(dx, closeTo(g.d(expected + 24), .01), reason: 'riga di $w');
      }
      // the cap of 280 (rows over 933 px, wider than the test surface)
      // is checked on the function
      expect(MsKeyRow.labelWidthFor(100), 180);
      expect(MsKeyRow.labelWidthFor(700), 210);
      expect(MsKeyRow.labelWidthFor(2000), 280);
    });

    testWidgets('the label drops to centre on the control', (t) async {
      await t.pumpWidget(
        _box(
          800,
          const MsKeyRow(
            label: 'Porta',
            line: MsLine.input,
            child: SizedBox(key: _b, width: 40, height: 48),
          ),
        ),
      );
      final g = PixelScope.of(t.element(find.byKey(_b)));
      final label = t.getRect(find.text('Porta'));
      final value = t.getRect(find.byKey(_b));
      expect(label.top - value.top, closeTo(g.d(12), .01));
    });

    testWidgets('narrow: label, value and trailing stacked', (t) async {
      await t.pumpWidget(
        _box(
          500,
          const MsKeyRow(
            key: _a,
            label: 'Cartella dati',
            hint: 'Dove l\'hub tiene i backup',
            source: 'MINESYNC_DATA',
            sourceLabel: 'impostato all\'avvio',
            trailing: SizedBox(key: _c, width: 40, height: 24),
            child: SizedBox(key: _b, width: 40, height: 24),
          ),
        ),
      );
      final g = PixelScope.of(t.element(find.byKey(_a)));
      final row = t.getRect(find.byKey(_a));
      final value = t.getRect(find.byKey(_b));
      final trail = t.getRect(find.byKey(_c));
      final source = t.getRect(find.text('MINESYNC_DATA'));
      expect(value.left, row.left);
      expect(value.top, closeTo(source.bottom + g.d(4), .01));
      expect(trail.top, greaterThan(value.bottom));
      expect(find.bySemanticsLabel('impostato all\'avvio: MINESYNC_DATA'), findsOneWidget);
    });

    testWidgets('long texts wrap, without ellipsis', (t) async {
      const long =
          'Etichetta molto lunga che non entra nella colonna dell\'etichetta e deve andare a capo';
      await t.pumpWidget(
        _box(
          600,
          const MsKeyList(
            children: [
              MsKeyRow(
                label: long,
                hint: long,
                source: 'MINESYNC_DATA_DIRECTORY_WITH_A_LONG_NAME',
                child: MsText(long),
              ),
              MsKeyRow(label: 'Versione', child: MsText('1.21.4')),
            ],
          ),
        ),
      );
      expect(t.takeException(), isNull);
      _expectNoEllipsis(t);
      expect(find.byType(MsDivider), findsOneWidget);
      // first and last row without margin towards the edge
      final list = t.getRect(find.byType(MsKeyList));
      expect(t.getRect(find.text(long).first).top, list.top);
      expect(t.getRect(find.text('1.21.4')).bottom, list.bottom);
    });
  });

  group('MsIconRow', () {
    Widget iconRow(double width) => _box(
      width,
      const MsIconRow(
        icon: SizedBox(key: _a, width: 24, height: 24),
        title: 'Java 21',
        description: 'Serve per avviare il server.\nInstallato da MineSync.',
        titleTrail: [MsPill('Pronto', tone: MsStatusTone.ok)],
        control: SizedBox(key: _b, width: 80, height: 36),
      ),
    );

    testWidgets('icon centred on the text block', (t) async {
      await t.pumpWidget(iconRow(700));
      final icon = t.getRect(find.byKey(_a));
      final top = t.getRect(find.text('Java 21')).top;
      final bottom = t.getRect(find.textContaining('Serve per')).bottom;
      // the title with the compact pill is 28 high (24 + outline): the
      // block starts from the title row
      final titleRow = t.getRect(find.byType(Wrap));
      expect(icon.center.dy, closeTo((titleRow.top + bottom) / 2, .51));
      expect(top, greaterThanOrEqualTo(titleRow.top));
      // the control sits on the right, on the same vertical
      final control = t.getRect(find.byKey(_b));
      expect(control.center.dy, closeTo(icon.center.dy, .51));
      expect(control.left, greaterThan(icon.right));
      _expectNoEllipsis(t);
    });

    testWidgets('narrow: control below the text, indented', (t) async {
      await t.pumpWidget(iconRow(400));
      final g = PixelScope.of(t.element(find.byKey(_a)));
      final icon = t.getRect(find.byKey(_a));
      final control = t.getRect(find.byKey(_b));
      final bottom = t.getRect(find.textContaining('Serve per')).bottom;
      final titleRow = t.getRect(find.byType(Wrap));
      expect(icon.center.dy, closeTo((titleRow.top + bottom) / 2, .51));
      expect(control.left, closeTo(icon.left + g.d(24 + 16), .01));
      expect(control.top, closeTo(bottom + g.d(10), .01));
    });
  });

  testWidgets('MsSettingRow: long title and value wrap', (t) async {
    const long = 'C:/Users/alice/AppData/Roaming/MineSync/instances/server-di-prova/world';
    await t.pumpWidget(
      _box(
        600,
        const MsSettingList(
          children: [
            MsSettingRow(
              title: 'Una cartella con un titolo lungo che deve andare a capo',
              icon: SizedBox(key: _a, width: 24, height: 24),
              tone: MsTextTone.warn,
              value: MsText(long),
              control: SizedBox(key: _b, width: 80, height: 36),
            ),
          ],
        ),
      ),
    );
    expect(t.takeException(), isNull);
    _expectNoEllipsis(t);
    // the value wraps instead of being shortened
    final g = PixelScope.of(t.element(find.byKey(_a)));
    expect(t.getSize(find.text(long)).height, greaterThan(g.d(24)));
  });

  testWidgets('compact chip, lock and badge: 24 face', (t) async {
    await t.pumpWidget(
      host(
        const Align(
          alignment: Alignment.topLeft,
          child: MsCompact(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MsChip('1.21.4', key: _a),
                MsLock(key: _b, label: 'Libero'),
                MsBadge('Salvato', key: _c, kind: MsBadgeKind.push),
              ],
            ),
          ),
        ),
      ),
    );
    final g = PixelScope.of(t.element(find.byKey(_a)));
    for (final k in [_a, _b, _c]) {
      // face 24 plus the 2 outline above and below
      expect(t.getSize(find.byKey(k)).height, closeTo(g.d(28), .01), reason: '$k');
    }
  });

  testWidgets('panel footer: 12 px visible above and below the actions', (t) async {
    await t.pumpWidget(
      _box(400, const MsPanelFoot(children: [SizedBox(key: _a, width: 80, height: 32)])),
    );
    final g = PixelScope.of(t.element(find.byKey(_a)));
    final foot = t.getRect(find.byType(MsPanelFoot));
    final action = t.getRect(find.byKey(_a));
    // the 2 px shadow hairline is at the top, inside the margin
    expect(action.top - foot.top - g.d(2), closeTo(g.d(12), .01));
    expect(foot.bottom - action.bottom, closeTo(g.d(12), .01));
  });

  testWidgets('alert without icon: the tone icon', (t) async {
    await t.pumpWidget(
      _box(
        500,
        const Column(
          children: [
            MsAlert(title: 'Info'),
            MsAlert(title: 'Ok', tone: MsAlertTone.ok),
            MsAlert(title: 'Attenzione', tone: MsAlertTone.warn),
            MsAlert(title: 'Errore', tone: MsAlertTone.err),
          ],
        ),
      ),
    );
    final icons = t.widgetList<MsIcon>(find.byType(MsIcon)).map((i) => i.icon).toList();
    expect(icons, [MsIcons.info, MsIcons.check, MsIcons.warn, MsIcons.x]);
  });

  testWidgets('MsFacts: term centred on a custom value, fixed column', (t) async {
    await t.pumpWidget(
      _box(
        500,
        const MsFacts(termWidth: 120, [
          MsFact(
            'Stato',
            'Pronto',
            child: MsPill('Pronto', key: _a, tone: MsStatusTone.ok),
          ),
          MsFact('Versione', '1.21.4'),
        ]),
      ),
    );
    final g = PixelScope.of(t.element(find.byKey(_a)));
    final term = t.getRect(find.text('Stato'));
    final pill = t.getRect(find.byKey(_a));
    expect(term.center.dy, closeTo(pill.center.dy, .51));
    expect(pill.left - term.left, closeTo(g.d(120 + 16), .01));
    // narrow: term above the value
    await t.pumpWidget(_box(160, const MsFacts([MsFact('Versione', '1.21.4')])));
    expect(
      t.getRect(find.text('1.21.4')).top,
      greaterThan(t.getRect(find.text('Versione')).bottom),
    );
  });
}
