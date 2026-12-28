// Parts of a setting row: error, default value, unsaved change.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../admin_data.dart';

/// Formats a field value for «Default: …» and «was …».
typedef ValueText = String Function(Object? v);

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

/// Foot of a field, only when there is something to say: «Changed», «was …»
/// with «Restore», and the default, with «Use the default», when it is not the
/// value now. [extra] goes after the default.
Widget? fieldFoot(
  BuildContext context, {
  required String section,
  required String field,
  required ValueText text,
  String? extra,
}) {
  final d = AdminScope.of(context);
  final s = context.s.admin;
  final def = d.defaultOf(section, field);
  final mod = d.modified(section, field);
  final differs =
      def != null &&
      !sameValue(def, d.value(section, field)) &&
      (mod == null || !sameValue(def, mod.was));
  final line = [if (differs) s.defaultIs(text(def)), ?extra].join(', ');
  MsText small(String t) => MsText(t, role: MsTextRole.bodyS, tone: MsTextTone.secondary);
  final parts = [
    if (mod != null) ...[
      MsChip(s.modified, tone: MsChipTone.warning),
      small(s.was(text(mod.was))),
      MsButton(
        label: s.restore,
        semanticLabel: '${s.restore} ${s.was(text(mod.was))}',
        onPressed: () => d.set(section, field, mod.was),
      ),
    ],
    if (line.isNotEmpty) small(line),
    if (differs)
      MsButton(
        label: s.useDefault,
        variant: MsButtonVariant.text,
        onPressed: () => d.set(section, field, def),
      ),
  ];
  return parts.isEmpty
      ? null
      : MsButtonScope(
          size: MsButtonSize.small,
          dense: true,
          child: MsWrap(children: parts),
        );
}

/// The feet of a row with two fields.
Widget? feet(List<Widget?> feet) {
  final shown = feet.nonNulls.toList();
  return shown.isEmpty ? null : MsStack(gap: 8, children: shown);
}

/// «on» / «off» for the defaults.
String onOff(BuildContext context, Object? v) =>
    v == true ? context.s.admin.defaultOn : context.s.admin.off.toLowerCase();

/// Masked value: «•••••••••••• 7f2a».
String masked(String? hint) => hint == null ? '' : '•••••••••••• $hint';
