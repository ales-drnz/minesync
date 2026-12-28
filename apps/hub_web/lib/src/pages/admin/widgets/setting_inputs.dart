// Settings with their control: number, switch, choice, text.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../admin_data.dart';
import 'setting_row.dart';

/// Numeric box that follows the field value and writes the drafts;
/// invalid text stays written with the error.
class NumberInput extends StatefulWidget {
  const NumberInput({
    super.key,
    required this.section,
    required this.field,
    required this.semanticLabel,
    this.unit,
    this.enabled = true,
  });

  final String section;
  final String field;
  final String semanticLabel;
  final String? unit;
  final bool enabled;

  @override
  State<NumberInput> createState() => _NumberInputState();
}

class _NumberInputState extends State<NumberInput> {
  final _c = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final d = AdminScope.of(context);
    final v = d.value(widget.section, widget.field) as int?;
    final typed = d.typed(widget.section, widget.field);
    // not what is in the box: «Restore», another admin, back from another section
    if (typed != null) {
      if (_c.text != typed) _c.text = typed;
    } else if (int.tryParse(_c.text.trim()) != v) {
      _c.text = v?.toString() ?? '';
    }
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
        raw,
        invalid: r == null ? s.invalid : s.rangeError(r.$1, r.$2),
      );
      return;
    }
    d.set(widget.section, widget.field, v);
  }

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    return MsTextInput(
      controller: _c,
      width: 88,
      unit: widget.unit,
      enabled: widget.enabled,
      keyboardType: TextInputType.number,
      error: fieldError(context, d, widget.section, widget.field),
      semanticLabel: widget.semanticLabel,
      onChanged: _changed,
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
  });

  final String section;
  final String field;
  final String label;
  final String? hint;
  final String unit;
  final ValueText text;

  @override
  Widget build(BuildContext context) => MsSettingRow(
    title: label,
    description: hint,
    control: NumberInput(section: section, field: field, semanticLabel: label, unit: unit),
    below: fieldFoot(context, section: section, field: field, text: text),
  );
}

/// Row with a switch.
class SwitchSetting extends StatelessWidget {
  const SwitchSetting({
    super.key,
    required this.section,
    required this.field,
    required this.label,
    this.hint,
  });

  final String section;
  final String field;
  final String label;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    return MsSettingRow(
      title: label,
      description: hint,
      control: MsSwitch(
        value: d.value(section, field) == true,
        semanticLabel: label,
        onChanged: (v) => d.set(section, field, v),
      ),
      below: fieldFoot(context, section: section, field: field, text: (v) => onOff(context, v)),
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
  });

  final String section;
  final String field;
  final String label;
  final String? hint;
  final List<(String, String)> options;

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    String text(Object? v) => options.firstWhere((o) => o.$1 == v, orElse: () => ('', '$v')).$2;
    return MsSettingRow(
      title: label,
      description: hint,
      wideControl: true,
      control: MsSegmented<String>(
        semanticLabel: label,
        value: d.value(section, field)! as String,
        segments: [for (final o in options) MsSegment(value: o.$1, label: o.$2)],
        onChanged: (v) => d.set(section, field, v),
      ),
      below: fieldFoot(context, section: section, field: field, text: text),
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
    this.width,
    required this.semanticLabel,
  });

  final String section;
  final String field;

  /// Error text for an unacceptable value, otherwise null.
  final String? Function(String value)? validate;
  final bool mono;
  final String? placeholder;
  final int? maxLength;

  /// In dp; all the width there is without it.
  final double? width;

  final String semanticLabel;

  @override
  State<TextSettingInput> createState() => _TextSettingInputState();
}

class _TextSettingInputState extends State<TextSettingInput> {
  final _c = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final d = AdminScope.of(context);
    final v =
        d.typed(widget.section, widget.field) ??
        (d.value(widget.section, widget.field) ?? '') as String;
    if (_c.text.trim() != v) _c.text = v;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _changed(String raw) {
    final v = raw.trim();
    final err = widget.validate?.call(v);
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
      width: widget.width,
      error: fieldError(context, d, widget.section, widget.field),
      semanticLabel: widget.semanticLabel,
      onChanged: _changed,
    );
  }
}
