// Righe con icona (MsIconRow, MsSettingRow), righe etichetta/valore
// (MsKeyRow, MsKeyList), varianti compatte e margini simmetrici del piede.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support.dart';

const _a = Key('a');
const _b = Key('b');
const _c = Key('c');

/// Riquadro largo [width] px logici (a dpr 1, 2 px di design per unità).
Widget _box(double width, Widget child) => host(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: width, child: child),
  ),
);

/// Nessun testo con un limite di righe o con i puntini.
void _expectNoEllipsis(WidgetTester t) {
  for (final r in t.widgetList<RichText>(find.byType(RichText))) {
    expect(r.maxLines, isNull, reason: r.text.toPlainText());
    expect(r.overflow, isNot(TextOverflow.ellipsis), reason: r.text.toPlainText());
  }
}

void _noop() {}

void main() {
  setUpAll(loadMsFonts);

  testWidgets('golden: righe con icona, impostazioni e chiave/valore', (t) async {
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

    testWidgets('colonna dell\'etichetta: 30 % della riga, fra 180 e 280', (t) async {
      for (final (w, expected) in const [(600.0, 180.0), (700.0, 210.0), (790.0, 237.0)]) {
        await t.pumpWidget(row(width: w));
        final g = PixelScope.of(t.element(find.byKey(_a)));
        final dx = t.getTopLeft(find.byKey(_b)).dx - t.getTopLeft(find.byKey(_a)).dx;
        expect(dx, closeTo(g.d(expected + 24), .01), reason: 'riga di $w');
      }
      // il tetto di 280 (righe oltre 933 px, più larghe della superficie di
      // prova) si verifica sulla funzione
      expect(MsKeyRow.labelWidthFor(100), 180);
      expect(MsKeyRow.labelWidthFor(700), 210);
      expect(MsKeyRow.labelWidthFor(2000), 280);
    });

    testWidgets('l\'etichetta scende per centrarsi sul controllo', (t) async {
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

    testWidgets('stretta: etichetta, valore e coda impilati', (t) async {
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

    testWidgets('testi lunghi vanno a capo, senza puntini', (t) async {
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
      // prima e ultima riga senza margine verso il bordo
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

    testWidgets('icona centrata sul blocco di testo', (t) async {
      await t.pumpWidget(iconRow(700));
      final icon = t.getRect(find.byKey(_a));
      final top = t.getRect(find.text('Java 21')).top;
      final bottom = t.getRect(find.textContaining('Serve per')).bottom;
      // il titolo con la pillola compatta è alto 28 (24 + contorno): il
      // blocco parte dalla riga del titolo
      final titleRow = t.getRect(find.byType(Wrap));
      expect(icon.center.dy, closeTo((titleRow.top + bottom) / 2, .51));
      expect(top, greaterThanOrEqualTo(titleRow.top));
      // il controllo sta a destra, sulla stessa verticale
      final control = t.getRect(find.byKey(_b));
      expect(control.center.dy, closeTo(icon.center.dy, .51));
      expect(control.left, greaterThan(icon.right));
      _expectNoEllipsis(t);
    });

    testWidgets('stretta: controllo sotto il testo, rientrato', (t) async {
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

  testWidgets('MsSettingRow: titolo e valore lunghi vanno a capo', (t) async {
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
    // il valore va a capo invece di accorciarsi
    final g = PixelScope.of(t.element(find.byKey(_a)));
    expect(t.getSize(find.text(long)).height, greaterThan(g.d(24)));
  });

  testWidgets('chip, lock e badge compatti: 24 di faccia', (t) async {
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
      // faccia 24 più il contorno di 2 sopra e sotto
      expect(t.getSize(find.byKey(k)).height, closeTo(g.d(28), .01), reason: '$k');
    }
  });

  testWidgets('piede del pannello: 12 px visibili sopra e sotto le azioni', (t) async {
    await t.pumpWidget(
      _box(400, const MsPanelFoot(children: [SizedBox(key: _a, width: 80, height: 32)])),
    );
    final g = PixelScope.of(t.element(find.byKey(_a)));
    final foot = t.getRect(find.byType(MsPanelFoot));
    final action = t.getRect(find.byKey(_a));
    // il filo d'ombra di 2 px sta in alto, dentro il margine
    expect(action.top - foot.top - g.d(2), closeTo(g.d(12), .01));
    expect(foot.bottom - action.bottom, closeTo(g.d(12), .01));
  });

  testWidgets('avviso senza icona: icona del tono', (t) async {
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

  testWidgets('MsFacts: termine centrato su un valore personalizzato, colonna fissa', (t) async {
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
    // stretta: termine sopra il valore
    await t.pumpWidget(_box(160, const MsFacts([MsFact('Versione', '1.21.4')])));
    expect(
      t.getRect(find.text('1.21.4')).top,
      greaterThan(t.getRect(find.text('Versione')).bottom),
    );
  });
}
