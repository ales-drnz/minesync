// Righe con icona come nelle app di sistema: icona centrata su titolo e
// descrizione, controllo tutto a destra (MsIconRow); le righe di
// impostazioni (MsSettingRow) ci aggiungono il valore attuale e MsSettingList
// le separa con un divisore.
import 'package:flutter/widgets.dart';

import '../../pixel/grid.dart';
import '../../pixel/render.dart';
import '../../icons/icons.g.dart';
import '../../icons/ms_icon.dart';
import '../../theme.dart';
import 'text.dart';

/// Larghezza (px di design) sotto la quale [MsIconRow] e [MsSettingRow]
/// mettono il controllo sotto il testo.
const double _narrow = 520;

/// Riga con un'icona centrata in verticale su un blocco di titolo e
/// descrizione, e un controllo facoltativo a destra.
///
/// Serve per elenchi di requisiti, di funzioni o di passaggi, per le schede
/// di stato e come base di [MsSettingRow]. Non ha margini propri: li dà il
/// contenitore (lista, pannello).
///
/// - [icon] sta in una colonna larga [iconSize] (predefinito 24) e prende
///   colore ([tone], predefinito il testo secondario) e dimensione da
///   [IconTheme].
/// - [title] è in grassetto con interlinea 20; [titleTrail] (pillole, dati)
///   gli sta accanto in una riga che va a capo, distanza 8, dentro
///   [MsCompact] (pillole alte 24).
/// - [description] è piccola, secondaria, con interlinea 18, subito sotto il
///   titolo.
/// - [control] sta a destra, a 24 px dal testo.
///
/// Sotto i 520 px di larghezza l'icona resta centrata sul solo testo e il
/// controllo va sotto, rientrato quanto icona e distanza (iconSize + 16),
/// 10 px più in basso. Nessun testo viene troncato: tutto va a capo.
class MsIconRow extends StatelessWidget {
  const MsIconRow({
    super.key,
    required this.icon,
    required this.title,
    this.tone,
    this.iconSize = 24,
    this.titleTrail = const [],
    this.description,
    this.control,
  });

  final Widget icon;

  /// Colore dell'icona; predefinito il testo secondario.
  final MsTextTone? tone;

  /// Lato dell'icona e larghezza della sua colonna, in px di design.
  final double iconSize;

  final String title;

  /// Elementi accanto al titolo (pillole, dati), compatti.
  final List<Widget> titleTrail;

  final String? description;

  /// Controllo a destra (interruttore, pulsante).
  final Widget? control;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    return _IconRowLayout(
      icon: icon,
      iconColor: tone == null ? c.text2 : msToneColor(c, tone!),
      iconSize: iconSize,
      text: _titleBlock(context, title, description, titleTrail),
      control: control,
    );
  }
}

/// Titolo e descrizione a interlinea stretta (20 e 18), senza spazio tra
/// loro; [trail] accanto al titolo in una riga che va a capo.
Widget _titleBlock(
  BuildContext context,
  String title,
  String? description,
  List<Widget> trail, {
  Widget? below,
}) {
  final g = PixelScope.of(context);
  final titleText = MsText(title, weight: 700, lineHeight: 20);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (trail.isEmpty)
        titleText
      else
        MsCompact(
          child: Wrap(
            spacing: g.d(8),
            runSpacing: g.d(4),
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [titleText, ...trail],
          ),
        ),
      if (description != null)
        MsText.small(description, tone: MsTextTone.secondary, lineHeight: 18),
      if (below != null) ...[const PixelGap(0, 4), below],
    ],
  );
}

/// Impaginazione comune di [MsIconRow] e [MsSettingRow].
class _IconRowLayout extends StatelessWidget {
  const _IconRowLayout({
    required this.icon,
    required this.iconColor,
    required this.iconSize,
    required this.text,
    required this.control,
    this.indent = false,
  });

  final Widget? icon;
  final Color iconColor;
  final double iconSize;
  final Widget text;
  final Widget? control;

  /// Colonna dell'icona vuota (riga che continua la precedente).
  final bool indent;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final hasLead = icon != null || indent;
    final lead = hasLead
        ? [
            SizedBox(
              width: g.d(iconSize),
              child: icon == null
                  ? null
                  : IconTheme(
                      data: IconThemeData(color: iconColor, size: g.d(iconSize)),
                      child: icon!,
                    ),
            ),
            SizedBox(width: g.d(16)),
          ]
        : const <Widget>[];
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < g.d(_narrow)) {
          // stretta: l'icona resta centrata sul testo, il controllo va sotto
          // rientrato sotto il testo
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ...lead,
                  Expanded(child: text),
                ],
              ),
              if (control != null)
                Padding(
                  padding: EdgeInsets.only(left: hasLead ? g.d(iconSize + 16) : 0, top: g.d(10)),
                  child: control,
                ),
            ],
          );
        }
        // il valore di una riga di impostazione può prendere tutto lo
        // spazio tranne il 40 % lasciato al testo
        final textMin = box.maxWidth * .4;
        final leadW = hasLead ? g.d(iconSize + 16) : 0.0;
        final controlMax = (box.maxWidth - leadW - g.d(24) - textMin).clamp(0.0, box.maxWidth);
        return Row(
          children: [
            ...lead,
            Expanded(child: text),
            if (control != null) ...[
              SizedBox(width: g.d(24)),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: controlMax),
                child: control,
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Una riga di impostazione, costruita sull'impaginazione di [MsIconRow].
///
/// A sinistra [title] in grassetto e, subito sotto, [description] in grigio,
/// a interlinea stretta; entrambi vanno a capo, senza puntini. [icon] (24 px,
/// colore [tone], predefinito il testo secondario) è centrata su titolo e
/// descrizione; [indent] lascia vuota la sua colonna.
///
/// [value] è il valore attuale (una cartella, una versione, "6 GB"): sta a
/// destra, prima del [control], in grigio, e va a capo se lo spazio non
/// basta (il testo a sinistra tiene almeno il 40 % della riga).
///
/// Sotto i 520 px di larghezza valore e controllo vanno sotto il testo,
/// rientrati sotto di esso, mentre l'icona resta centrata sul testo.
///
/// Sopra e sotto ha 16 px; in [MsSettingList] la prima e l'ultima riga non
/// li hanno verso il bordo (li dà il pannello), vedi [edgeTop] ed
/// [edgeBottom].
class MsSettingRow extends StatelessWidget {
  const MsSettingRow({
    super.key,
    required this.title,
    required this.control,
    this.icon,
    this.tone,
    this.indent = false,
    this.value,
    this.description,
    this.source,
    this.sourceLabel,
    this.below,
    this.edgeTop = false,
    this.edgeBottom = false,
  });

  /// Origine fissa del valore (es. `MINESYNC_DATA`), sotto la descrizione
  /// con il lucchetto, come in [MsKeyRow].
  final String? source;

  /// Prefisso di [source] per gli screen reader.
  final String? sourceLabel;

  /// Sotto la descrizione (e [source]), nella colonna del testo: piedi del
  /// campo come «Predefinito: …».
  final Widget? below;

  /// Prima o ultima riga: niente spazio verso il bordo, lo dà già il
  /// pannello (16), così sopra e sotto il controllo c'è lo stesso spazio in
  /// ogni riga. [MsSettingList] li imposta da sé.
  final bool edgeTop;
  final bool edgeBottom;

  final String title;
  final Widget control;
  final Widget? icon;

  /// Colore dell'icona; predefinito il testo secondario.
  final MsTextTone? tone;

  /// Lascia vuota la colonna dell'icona (riga che continua la precedente).
  final bool indent;
  final Widget? value;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    final g = PixelScope.of(context);
    final edges = _RowEdges.maybeOf(context);
    final top = edgeTop || (edges?.top ?? false);
    final bottom = edgeBottom || (edges?.bottom ?? false);
    final trail = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (value != null) ...[
          Flexible(
            child: DefaultTextStyle.merge(
              style: TextStyle(color: c.text2),
              child: value!,
            ),
          ),
          SizedBox(width: g.d(16)),
        ],
        control,
      ],
    );
    return Padding(
      padding: EdgeInsets.only(top: top ? 0 : g.d(16), bottom: bottom ? 0 : g.d(16)),
      child: _IconRowLayout(
        icon: icon,
        indent: indent,
        iconColor: tone == null ? c.text2 : msToneColor(c, tone!),
        iconSize: 24,
        text: _titleBlock(
          context,
          title,
          description,
          const [],
          below: source == null && below == null
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (source != null) _SourceLine(source: source!, label: sourceLabel),
                    if (source != null && below != null) const PixelGap(0, 8),
                    ?below,
                  ],
                ),
        ),
        control: trail,
      ),
    );
  }
}

/// Righe di impostazione ([MsSettingRow]) separate da [MsDivider].
///
/// La prima riga non ha spazio sopra e l'ultima non ne ha sotto: il margine
/// verso il bordo lo dà il pannello che contiene la lista.
class MsSettingList extends StatelessWidget {
  const MsSettingList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _dividedRows(children);
}

/// Colonna di righe separate da [MsDivider]; la prima e l'ultima sanno di
/// esserlo (vedi [_RowEdges]) e tolgono il margine verso il bordo.
Widget _dividedRows(List<Widget> children) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    for (var i = 0; i < children.length; i++) ...[
      if (i > 0) const MsDivider(),
      _RowEdges(top: i == 0, bottom: i == children.length - 1, child: children[i]),
    ],
  ],
);

/// Dice a una riga di lista se è la prima ([top]) o l'ultima ([bottom]).
class _RowEdges extends InheritedWidget {
  const _RowEdges({required this.top, required this.bottom, required super.child});

  final bool top;
  final bool bottom;

  static _RowEdges? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_RowEdges>();

  @override
  bool updateShouldNotify(_RowEdges old) => old.top != top || old.bottom != bottom;
}

/// Altezza della prima riga del valore di una [MsKeyRow]: l'etichetta
/// scende di (altezza − 24) / 2 così la sua prima riga è centrata sul
/// controllo.
enum MsLine {
  /// Testo semplice (24 px).
  text(24),

  /// Interruttore o pulsante (40 px).
  toggle(40),

  /// Campo di testo o selettore (48 px).
  input(48);

  const MsLine(this.height);

  /// Altezza in px di design.
  final double height;
}

/// Riga etichetta/valore: l'etichetta in una colonna di larghezza fissa,
/// il valore accanto, a capo quanto serve.
///
/// - La colonna dell'etichetta è larga il 30 % della riga, fra 180 e 280 px
///   di design ([labelWidth] la fissa): righe della stessa lista hanno la
///   stessa larghezza e quindi la stessa colonna. Fra etichetta e valore 24.
/// - L'etichetta ([label], grassetto) può avere sotto un [hint] (piccolo,
///   secondario, a 2 px) e una riga [source] con il lucchetto e il nome in
///   monospazio (es. la variabile d'ambiente che la imposta); per gli
///   screen reader la riga si legge «[sourceLabel]: [source]».
/// - [line] dice quanto è alta la prima riga del valore: l'etichetta scende
///   per centrarsi su di essa.
/// - Con [compact] (predefinito, valori di sola lettura) il valore sta in
///   [MsCompact]: pillole e pulsanti piccoli sono alti 24. Gli editor
///   passano false.
/// - [trailing] sta tutto a destra, a 16 px dal valore.
///
/// Sopra e sotto ha 12 px; in [MsKeyList] la prima e l'ultima riga non li
/// hanno verso il bordo. Sotto i 560 px di larghezza etichetta, valore
/// (4 px più sotto) e [trailing] si impilano. Nessun testo viene troncato.
class MsKeyRow extends StatelessWidget {
  const MsKeyRow({
    super.key,
    required this.label,
    required this.child,
    this.hint,
    this.source,
    this.sourceLabel,
    this.line = MsLine.text,
    this.trailing,
    this.compact = true,
    this.labelWidth,
    this.edgeTop = false,
    this.edgeBottom = false,
  });

  final String label;

  /// Il valore (testo, pillole, un editor).
  final Widget child;

  final String? hint;

  /// Origine fissa del valore (es. `MINESYNC_DATA`), mostrata con un
  /// lucchetto.
  final String? source;

  /// Prefisso di [source] per gli screen reader (es. «impostato
  /// all'avvio»).
  final String? sourceLabel;

  final MsLine line;
  final Widget? trailing;
  final bool compact;

  /// Larghezza della colonna dell'etichetta in px di design, al posto di
  /// quella calcolata dalla larghezza della riga.
  final double? labelWidth;

  /// Prima o ultima riga fuori da [MsKeyList]: niente spazio verso il bordo.
  final bool edgeTop;
  final bool edgeBottom;

  /// Larghezza (px di design) sotto la quale la riga si impila.
  static const double narrowWidth = 560;

  /// Colonna dell'etichetta, in px di design, per una riga larga [rowWidth]
  /// px di design: il 30 %, fra 180 e 280.
  static double labelWidthFor(double rowWidth) => (rowWidth * .3).clamp(180.0, 280.0);

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final edges = _RowEdges.maybeOf(context);
    final top = edgeTop || (edges?.top ?? false);
    final bottom = edgeBottom || (edges?.bottom ?? false);
    final labelBlock = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MsText(label, weight: 700),
        if (hint != null) ...[
          const PixelGap(0, 2),
          MsText.small(hint!, tone: MsTextTone.secondary),
        ],
        if (source != null) ...[
          const PixelGap(0, 2),
          _SourceLine(source: source!, label: sourceLabel),
        ],
      ],
    );
    final value = compact ? MsCompact(child: child) : child;
    return Padding(
      padding: EdgeInsets.only(top: top ? 0 : g.d(12), bottom: bottom ? 0 : g.d(12)),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth / g.d(1);
          if (w < narrowWidth) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                labelBlock,
                const PixelGap(0, 4),
                value,
                if (trailing != null) ...[const PixelGap(0, 8), trailing!],
              ],
            );
          }
          final lw = labelWidth ?? labelWidthFor(w);
          // l'etichetta scende per centrare la sua prima riga sul controllo
          final push = (line.height - 24) / 2;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: g.d(lw),
                child: Padding(
                  padding: EdgeInsets.only(top: g.d(push)),
                  child: labelBlock,
                ),
              ),
              SizedBox(width: g.d(24)),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  heightFactor: 1,
                  child: value,
                ),
              ),
              if (trailing != null) ...[SizedBox(width: g.d(16)), trailing!],
            ],
          );
        },
      ),
    );
  }
}

/// Riga dell'origine fissa: lucchetto 16 e nome in monospazio terziario.
class _SourceLine extends StatelessWidget {
  const _SourceLine({required this.source, required this.label});

  final String source;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    return Semantics(
      container: true,
      label: label == null ? source : '$label: $source',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MsIcon(MsIcons.lock, size: 16, color: c.text3),
          const PixelGap(6, 0),
          Flexible(child: MsText.mono(source, tone: MsTextTone.tertiary)),
        ],
      ),
    );
  }
}

/// Righe [MsKeyRow] separate da [MsDivider]; la prima e l'ultima non hanno
/// spazio verso il bordo (lo dà il pannello).
class MsKeyList extends StatelessWidget {
  const MsKeyList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _dividedRows(children);
}
