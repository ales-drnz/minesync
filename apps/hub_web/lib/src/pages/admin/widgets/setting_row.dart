// Row of a setting: label, explanation, control, error and default value.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../widgets/page.dart';
import '../admin_data.dart';

/// Formats a field value for «Default: …» and «was …».
typedef ValueText = String Function(Object? v);

/// Tells a [SettingRow] that it is the first of the box.
class FirstRow extends InheritedWidget {
  const FirstRow({required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FirstRow>() != null;

  @override
  bool updateShouldNotify(FirstRow old) => false;
}

/// «Read only» chip with the padlock, for a box's head.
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

  /// Below the help: error, default, «Changed» ([FieldFoot]).
  final Widget? foot;

  /// Height of the control; [MsLine.text] without [compact] is a group.
  final MsLine line;

  /// Last row of the box: no line below.
  final bool last;

  /// Read-only values: pills and chips 24 high.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final first = FirstRow.of(context);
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

/// Foot of a field: error, «Default: …» (with «Use the default» if
/// different), «Changed · was … · Restore».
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

  /// Default text in place of «Default: value».
  final String? defaultText;

  /// Extra line before the default (e.g. «12 of 40 characters»).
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
        // «Use the default» appears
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

/// «on» / «off» for the defaults.
String onOff(BuildContext context, Object? v) =>
    v == true ? context.s.admin.defaultOn : context.s.admin.off.toLowerCase();

/// Masked value: «•••••••••••• 7f2a».
String masked(String? hint) => hint == null ? '' : '•••••••••••• $hint';

/// Phone window (less than 600 design px).
bool narrow(BuildContext context) => designWidth(context, MediaQuery.sizeOf(context).width) < 600;
