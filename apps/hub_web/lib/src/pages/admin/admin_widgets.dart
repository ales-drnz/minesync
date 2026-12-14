// Parts shared by the Admin sections: section box with «a caldo», setting row
// (like MsSettingRow in the app: label, help, environment variable and foot on
// the left, control against the right edge), field foot (error, «Predefinito:
// …», «Modificato · era … · Ripristina»), numeric fields, switches, choices.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../shell/feedback.dart';
import '../../widgets/page.dart';
import 'admin_data.dart';

/// Formats a field value for «Predefinito: …» and «era …».
typedef ValueText = String Function(Object? v);

/// A section like an app settings page: at the top the name (h2) with the intro
/// text below and, on the right, «a caldo» and the other actions; below, the
/// box with the rows, without a title (the head provides it). The section icon
/// lives in the menu.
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

  /// Section icon (kept for those who use it in the menu).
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
      // on the phone «a caldo» would take room away from the title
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
              // the first row has no space above: the panel provides it
              for (var i = 0; i < children.length; i++)
                i == 0 ? _FirstRow(child: children[i]) : children[i],
            ],
          ),
        ),
      ],
    );
  }
}

/// Tells a [SettingRow] that it is the first of the box.
class _FirstRow extends InheritedWidget {
  const _FirstRow({required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_FirstRow>() != null;

  @override
  bool updateShouldNotify(_FirstRow old) => false;
}

/// «Sola lettura» chip with the padlock, for a box's head.
class ReadOnlyChip extends StatelessWidget {
  const ReadOnlyChip({super.key});

  @override
  Widget build(BuildContext context) =>
      MsCompact(child: MsChip(context.s.admin.access.readOnly, icon: const MsIcon(MsIcons.lock)));
}

/// A setting row like in the app settings ([MsSettingRow]): label, help, fixed
/// origin ([source], the environment variable, with the padlock) and the field
/// foot ([foot]) on the left with all the space, the control against the right
/// edge; groups ([MsLine.text] not [compact]: boxes, lists) go below the label
/// at full width. Rows are separated by a divider; the first and the last
/// ([last]) have no space towards the edge.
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

  /// Wide editor (slider with box, several fields, help that opens): goes below
  /// the label at full width like a group.
  final bool wide;

  /// Environment variable that sets the value at startup.
  final String? source;

  /// Below the help: error, default, «Modificato» ([FieldFoot]).
  final Widget? foot;

  /// Height of the control; [MsLine.text] without [compact] is a group.
  final MsLine line;

  /// Last row of the box: no line below.
  final bool last;

  /// Read-only values: pills and chips 24 high.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final first = _FirstRow.of(context);
    // on the phone every editor goes below the label: it does not fit on the
    // right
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

/// Error text of a field: the local one or, if the hub rejected it (empty
/// text), the field's limits.
String? fieldError(BuildContext context, AdminData d, String section, String field) {
  final e = d.errorOf(section, field);
  if (e == null) return null;
  if (e.isNotEmpty) return e;
  final r = fieldRanges['$section.$field'];
  final s = context.s.admin;
  return r == null ? s.invalid : s.rangeError(r.$1, r.$2);
}

/// Foot of a field: error, «Predefinito: …» (with «Usa il predefinito» if
/// different), «Modificato · era … · Ripristina».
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

  /// Default text in place of «Predefinito: value».
  final String? defaultText;

  /// Extra line before the default (e.g. «12 di 40 caratteri»).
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
        // compact button and pill (24): the row does not change height when
        // «Usa il predefinito» appears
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

/// Numeric box (112 px) that follows the field value and writes the drafts;
/// invalid text stays written with the error.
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
    // the value changed from outside (Ripristina, another admin): rewritten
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

/// Row with a number and its unit.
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

  /// Below the box, before the foot (examples, short previews).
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

/// Row with an «Attivo» switch.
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

  /// Foot in place of the field's (e.g. two fields together).
  final Widget? footWidget;

  final String section;
  final String field;
  final String label;
  final String? hint;
  final bool last;
  final bool foot;

  /// Controls that depend on the switch (e.g. the minutes).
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

/// «attivo» / «spento» for the defaults.
String onOff(BuildContext context, Object? v) =>
    v == true ? context.s.admin.defaultOn : context.s.admin.off.toLowerCase();

/// Row with a segmented choice.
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

/// Masked value: «•••••••••••• 7f2a».
String masked(String? hint) => hint == null ? '' : '•••••••••••• $hint';

/// Disk color: error below the threshold, warning below double.
MsStatusTone diskTone(DiskInfo d) => d.free < d.minFree
    ? MsStatusTone.err
    : d.free < d.minFree * 2
    ? MsStatusTone.warn
    : MsStatusTone.ok;

/// Share of disk used, 0–1.
double diskUsed(DiskInfo d) => d.total <= 0 ? 0 : (1 - d.free / d.total).clamp(0.0, 1.0);

/// Content while a part has not arrived yet or has failed.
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

/// Text box bound to a field (hub name, chat, topic); the text is saved without
/// surrounding spaces.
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

  /// Error text for an unacceptable value, otherwise null.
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

/// Phone window (less than 600 design px).
bool narrow(BuildContext context) => designWidth(context, MediaQuery.sizeOf(context).width) < 600;
