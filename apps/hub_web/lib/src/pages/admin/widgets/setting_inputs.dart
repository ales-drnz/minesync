// Settings with their control: number, switch, choice, text.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../admin_data.dart';
import 'setting_row.dart';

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
    // the value changed from outside («Restore», another admin): rewritten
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

/// Row with an «On» switch.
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
