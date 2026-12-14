// Pezzi comuni alle sezioni Admin: riquadro della sezione con «a caldo»,
// riga di un'impostazione (come MsSettingRow nell'app: etichetta, aiuto,
// variabile d'ambiente e piede a sinistra, controllo contro il bordo destro), piede del campo (errore,
// «Predefinito: …», «Modificato · era … · Ripristina»), campi numerici,
// interruttori, scelte.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../shell/feedback.dart';
import '../../widgets/page.dart';
import 'admin_data.dart';

/// Formatta un valore di un campo per «Predefinito: …» e «era …».
typedef ValueText = String Function(Object? v);

/// Una sezione come una pagina delle impostazioni dell'app: in testa il
/// nome (h2) con il testo introduttivo sotto e, a destra, «a caldo» e le
/// altre azioni; sotto il riquadro con le righe, senza titolo (lo dà la
/// testa). L'icona della sezione sta nel menu.
class SectionPanel extends StatelessWidget {
  const SectionPanel({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.lead,
    this.hot = true,
    this.actions = const [],
    this.foot = const [],
  });

  final String title;

  /// Icona della sezione (resta per chi la usa nel menu).
  final MsIconData icon;
  final String? lead;
  final bool hot;
  final List<Widget> actions;
  final List<Widget> children;
  final List<Widget> foot;

  @override
  Widget build(BuildContext context) {
    final s = context.s.admin;
    final g = PixelScope.of(context);
    final trail = [
      ...actions,
      // sul telefono «a caldo» toglierebbe posto al titolo
      if (hot && !narrow(context))
        MsPill(s.hotChip, tone: MsStatusTone.ok, icon: const MsIcon(MsIcons.signal)),
    ];
    final head = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: MsStack(
              gap: 4,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MsText(title, kind: MsTextKind.h2),
                if (lead != null) MsText(lead!, tone: MsTextTone.secondary),
              ],
            ),
          ),
        ),
        if (trail.isNotEmpty) ...[SizedBox(width: g.d(16)), MsRow(gap: 8, children: trail)],
      ],
    );
    return MsStack(
      gap: 16,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        MsPanel(
          semanticLabel: title,
          foot: foot,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // la prima riga non ha spazio sopra: lo dà il pannello
              for (var i = 0; i < children.length; i++)
                i == 0 ? _FirstRow(child: children[i]) : children[i],
            ],
          ),
        ),
      ],
    );
  }
}

/// Dice a una [SettingRow] che è la prima del riquadro.
class _FirstRow extends InheritedWidget {
  const _FirstRow({required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_FirstRow>() != null;

  @override
  bool updateShouldNotify(_FirstRow old) => false;
}

/// Chip «Sola lettura» con il lucchetto, per la testa di un riquadro.
class ReadOnlyChip extends StatelessWidget {
  const ReadOnlyChip({super.key});

  @override
  Widget build(BuildContext context) =>
      MsCompact(child: MsChip(context.s.admin.access.readOnly, icon: const MsIcon(MsIcons.lock)));
}

/// Riga di un'impostazione come nelle impostazioni dell'app
/// ([MsSettingRow]): etichetta, aiuto, origine fissa ([source], la
/// variabile d'ambiente, con il lucchetto) e piede del campo ([foot]) a
/// sinistra con tutto lo spazio, il controllo contro il bordo destro; i
/// gruppi ([MsLine.text] non [compact]: caselle, elenchi) vanno sotto
/// l'etichetta a tutta larghezza. Le righe sono separate da un divisore;
/// la prima e l'ultima ([last]) non hanno spazio verso il bordo.
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.label,
    required this.child,
    this.hint,
    this.source,
    this.foot,
    this.last = false,
    this.line = MsLine.text,
    this.compact = false,
    this.wide = false,
  });

  final String label;
  final String? hint;
  final Widget child;

  /// Editor largo (cursore con casella, più campi, aiuto che si apre): va
  /// sotto l'etichetta a tutta larghezza come un gruppo.
  final bool wide;

  /// Variabile d'ambiente che imposta il valore all'avvio.
  final String? source;

  /// Sotto l'aiuto: errore, predefinito, «Modificato» ([FieldFoot]).
  final Widget? foot;

  /// Altezza del controllo; [MsLine.text] senza [compact] è un gruppo.
  final MsLine line;

  /// Ultima riga del riquadro: niente linea sotto.
  final bool last;

  /// Valori di sola lettura: pillole e chip alti 24.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final first = _FirstRow.of(context);
    // sul telefono ogni editor va sotto l'etichetta: a destra non ci sta
    final group = wide || (line == MsLine.text && !compact) || (!compact && narrow(context));
    final sourceLabel = source == null ? null : context.s.admin.envSet;
    final Widget row;
    if (group) {
      final g = PixelScope.of(context);
      row = Padding(
        padding: EdgeInsets.only(top: first ? 0 : g.d(16), bottom: last ? 0 : g.d(16)),
        child: MsStack(
          gap: 12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MsSettingRow(
              title: label,
              description: hint,
              source: source,
              sourceLabel: sourceLabel,
              control: const SizedBox.shrink(),
              edgeTop: true,
              edgeBottom: true,
            ),
            child,
            ?foot,
          ],
        ),
      );
    } else {
      row = MsSettingRow(
        title: label,
        description: hint,
        source: source,
        sourceLabel: sourceLabel,
        below: foot,
        control: compact ? MsCompact(child: child) : child,
        edgeTop: first,
        edgeBottom: last,
      );
    }
    if (last) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [row, const MsDivider()],
    );
  }
}

/// Testo dell'errore di un campo: quello locale o, se l'hub l'ha rifiutato
/// (testo vuoto), i limiti del campo.
String? fieldError(BuildContext context, AdminData d, String section, String field) {
  final e = d.errorOf(section, field);
  if (e == null) return null;
  if (e.isNotEmpty) return e;
  final r = fieldRanges['$section.$field'];
  final s = context.s.admin;
  return r == null ? s.invalid : s.rangeError(r.$1, r.$2);
}

/// Piede di un campo: errore, «Predefinito: …» (con «Usa il predefinito»
/// se diverso), «Modificato · era … · Ripristina».
class FieldFoot extends StatelessWidget {
  const FieldFoot({
    super.key,
    required this.section,
    required this.field,
    required this.text,
    this.defaultText,
    this.extra,
  });

  final String section;
  final String field;
  final ValueText text;

  /// Testo del predefinito al posto di «Predefinito: valore».
  final String? defaultText;

  /// Riga in più prima del predefinito (es. «12 di 40 caratteri»).
  final String? extra;

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final s = context.s.admin;
    final err = fieldError(context, d, section, field);
    final def = d.defaultOf(section, field);
    final mod = d.modified(section, field);
    final differs = def != null && !sameValue(def, d.value(section, field));
    final defLine = [
      defaultText ?? (def == null ? null : s.defaultIs(text(def))),
      ?extra,
    ].whereType<String>().join(', ');
    return MsStack(
      gap: 8,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (err != null) MsFieldError(err),
        // pulsante e pillola compatti (24): la riga non cambia altezza quando
        // compare «Usa il predefinito»
        if (defLine.isNotEmpty)
          MsCompact(
            child: MsRow(
              gap: 8,
              children: [
                MsText.small(defLine, tone: MsTextTone.tertiary),
                if (differs && mod == null)
                  MsButton(
                    label: s.useDefault,
                    size: MsButtonSize.sm,
                    variant: MsButtonVariant.ghost,
                    onPressed: () => d.set(section, field, def),
                  ),
              ],
            ),
          ),
        if (mod != null)
          MsCompact(
            child: MsRow(
              gap: 8,
              children: [
                MsPill(s.modified, tone: MsStatusTone.warn),
                MsText.small(s.was(text(mod.was)), tone: MsTextTone.secondary),
                MsButton(
                  label: s.restore,
                  size: MsButtonSize.sm,
                  variant: MsButtonVariant.ghost,
                  semanticLabel: '${s.restore} ${s.was(text(mod.was))}',
                  onPressed: () => d.set(section, field, mod.was),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Casella numerica (112 px) che segue il valore del campo e scrive le
/// bozze; il testo non valido resta scritto con l'errore.
class NumberInput extends StatefulWidget {
  const NumberInput({
    super.key,
    required this.section,
    required this.field,
    this.width = 112,
    this.semanticLabel,
    this.enabled = true,
  });

  final String section;
  final String field;
  final double width;
  final String? semanticLabel;
  final bool enabled;

  @override
  State<NumberInput> createState() => _NumberInputState();
}

class _NumberInputState extends State<NumberInput> {
  final _c = TextEditingController();
  int? _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final v = AdminScope.of(context).value(widget.section, widget.field) as int?;
    // il valore è cambiato da fuori (Ripristina, un altro admin): si riscrive
    if (v != _shown && int.tryParse(_c.text.trim()) != v) _c.text = v?.toString() ?? '';
    _shown = v;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _changed(String raw) {
    final d = AdminScope.read(context);
    final s = context.s.admin;
    final r = fieldRanges['${widget.section}.${widget.field}'];
    final v = int.tryParse(raw.trim());
    if (v == null || (r != null && (v < r.$1 || v > r.$2))) {
      d.set(
        widget.section,
        widget.field,
        null,
        invalid: r == null ? s.invalid : s.rangeError(r.$1, r.$2),
      );
      return;
    }
    _shown = v;
    d.set(widget.section, widget.field, v);
  }

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    return SizedBox(
      width: PixelScope.of(context).d(widget.width),
      child: MsTextInput(
        controller: _c,
        mono: true,
        enabled: widget.enabled,
        keyboardType: TextInputType.number,
        error: d.errorOf(widget.section, widget.field) != null,
        semanticLabel: widget.semanticLabel,
        onChanged: _changed,
      ),
    );
  }
}

/// Riga con un numero e la sua unità.
class NumberSetting extends StatelessWidget {
  const NumberSetting({
    super.key,
    required this.section,
    required this.field,
    required this.label,
    required this.unit,
    required this.text,
    this.hint,
    this.defaultText,
    this.extra,
    this.last = false,
    this.below,
  });

  final String section;
  final String field;
  final String label;
  final String? hint;
  final String unit;
  final ValueText text;
  final String? defaultText;
  final String? extra;
  final bool last;

  /// Sotto la casella, prima del piede (esempi, anteprime brevi).
  final Widget? below;

  @override
  Widget build(BuildContext context) => SettingRow(
    label: label,
    hint: hint,
    last: last,
    line: MsLine.input,
    foot: FieldFoot(
      section: section,
      field: field,
      text: text,
      defaultText: defaultText,
      extra: extra,
    ),
    child: MsStack(
      gap: 8,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        MsRow(
          gap: 8,
          children: [
            NumberInput(section: section, field: field, semanticLabel: label),
            MsText(unit, tone: MsTextTone.secondary),
          ],
        ),
        ?below,
      ],
    ),
  );
}

/// Riga con un interruttore «Attivo».
class SwitchSetting extends StatelessWidget {
  const SwitchSetting({
    super.key,
    required this.section,
    required this.field,
    required this.label,
    this.hint,
    this.last = false,
    this.foot = true,
    this.footWidget,
    this.after,
  });

  /// Piede al posto di quello del campo (es. due campi insieme).
  final Widget? footWidget;

  final String section;
  final String field;
  final String label;
  final String? hint;
  final bool last;
  final bool foot;

  /// Controlli che dipendono dall'interruttore (es. i minuti).
  final Widget? after;

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final s = context.s.admin;
    final on = d.value(section, field) == true;
    return SettingRow(
      label: label,
      hint: hint,
      last: last,
      line: MsLine.toggle,
      foot:
          footWidget ??
          (foot ? FieldFoot(section: section, field: field, text: (v) => onOff(context, v)) : null),
      child: MsStack(
        gap: 8,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          MsSwitch(
            value: on,
            label: on ? s.on : s.off,
            semanticLabel: label,
            onChanged: (v) => d.set(section, field, v),
          ),
          ?after,
        ],
      ),
    );
  }
}

/// «attivo» / «spento» per i predefiniti.
String onOff(BuildContext context, Object? v) =>
    v == true ? context.s.admin.defaultOn : context.s.admin.off.toLowerCase();

/// Riga con una scelta a segmenti.
class ChoiceSetting extends StatelessWidget {
  const ChoiceSetting({
    super.key,
    required this.section,
    required this.field,
    required this.label,
    required this.options,
    this.hint,
    this.last = false,
  });

  final String section;
  final String field;
  final String label;
  final String? hint;
  final List<(String, String)> options;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    String text(Object? v) => options.firstWhere((o) => o.$1 == v, orElse: () => ('', '$v')).$2;
    return SettingRow(
      label: label,
      hint: hint,
      last: last,
      line: MsLine.toggle,
      foot: FieldFoot(section: section, field: field, text: text),
      child: MsSegmented<String>(
        semanticLabel: label,
        value: d.value(section, field)! as String,
        segments: [for (final o in options) MsSegment(value: o.$1, label: o.$2)],
        onChanged: (v) => d.set(section, field, v),
      ),
    );
  }
}

/// Valore mascherato: «•••••••••••• 7f2a».
String masked(String? hint) => hint == null ? '' : '•••••••••••• $hint';

/// Colore del disco: errore sotto la soglia, avviso sotto il doppio.
MsStatusTone diskTone(DiskInfo d) => d.free < d.minFree
    ? MsStatusTone.err
    : d.free < d.minFree * 2
    ? MsStatusTone.warn
    : MsStatusTone.ok;

/// Quota di disco usata, 0–1.
double diskUsed(DiskInfo d) => d.total <= 0 ? 0 : (1 - d.free / d.total).clamp(0.0, 1.0);

/// Contenuto mentre una parte non è ancora arrivata o è fallita.
class LoadState extends StatelessWidget {
  const LoadState({super.key, this.error, required this.title, this.onRetry});

  final Object? error;
  final String title;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (error == null) {
      return const MsStack(
        gap: 12,
        children: [MsSkeleton.title(), MsSkeleton.text(), MsSkeleton.short()],
      );
    }
    final s = context.s;
    return MsAlert(
      tone: MsAlertTone.err,
      title: title,
      text: errorText(s, error!),
      actions: [
        if (onRetry != null)
          MsButton(
            label: s.common.retry,
            size: MsButtonSize.sm,
            icon: const MsIcon(MsIcons.refresh),
            onPressed: onRetry,
          ),
      ],
    );
  }
}

/// Casella di testo legata a un campo (nome dell'hub, chat, topic); il
/// testo si salva senza spazi ai lati.
class TextSettingInput extends StatefulWidget {
  const TextSettingInput({
    super.key,
    required this.section,
    required this.field,
    this.validate,
    this.mono = false,
    this.placeholder,
    this.maxLength,
    this.semanticLabel,
  });

  final String section;
  final String field;

  /// Testo dell'errore per un valore non accettabile, altrimenti null.
  final String? Function(String value)? validate;
  final bool mono;
  final String? placeholder;
  final int? maxLength;
  final String? semanticLabel;

  @override
  State<TextSettingInput> createState() => _TextSettingInputState();
}

class _TextSettingInputState extends State<TextSettingInput> {
  final _c = TextEditingController();
  String? _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final v = (AdminScope.of(context).value(widget.section, widget.field) ?? '') as String;
    if (v != _shown && _c.text.trim() != v) _c.text = v;
    _shown = v;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _changed(String raw) {
    final v = raw.trim();
    final err = widget.validate?.call(v);
    if (err == null) _shown = v;
    AdminScope.read(context).set(widget.section, widget.field, v, invalid: err);
  }

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    return MsTextInput(
      controller: _c,
      mono: widget.mono,
      placeholder: widget.placeholder,
      maxLength: widget.maxLength,
      error: d.errorOf(widget.section, widget.field) != null,
      semanticLabel: widget.semanticLabel,
      onChanged: _changed,
    );
  }
}

/// Finestra da telefono (meno di 600 px di design).
bool narrow(BuildContext context) => designWidth(context, MediaQuery.sizeOf(context).width) < 600;
