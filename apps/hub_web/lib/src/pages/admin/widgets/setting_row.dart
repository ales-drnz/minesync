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

/// Foot of a field: «Default: …» (with «Use the default» if different),
/// «Changed», «was …» and «Restore»; null if there is nothing to say.
/// [defaultText] goes in place of «Default: value», [extra] after it.
Widget? fieldFoot(
  BuildContext context, {
  required String section,
  required String field,
  required ValueText text,
  String? defaultText,
  String? extra,
}) {
  final d = AdminScope.of(context);
  final s = context.s.admin;
  final def = d.defaultOf(section, field);
  final mod = d.modified(section, field);
  final differs = def != null && !sameValue(def, d.value(section, field));
  final defLine = [
    defaultText ?? (def == null ? null : s.defaultIs(text(def))),
    ?extra,
  ].whereType<String>().join(', ');
  MsText small(String t) => MsText(t, role: MsTextRole.bodyS, tone: MsTextTone.secondary);
  final lines = [
    if (defLine.isNotEmpty)
      MsWrap(
        children: [
          small(defLine),
          if (differs && mod == null)
            MsButton(label: s.useDefault, onPressed: () => d.set(section, field, def)),
        ],
      ),
    if (mod != null)
      MsWrap(
        children: [
          MsChip(s.modified, tone: MsChipTone.warning),
          small(s.was(text(mod.was))),
          MsButton(
            label: s.restore,
            semanticLabel: '${s.restore} ${s.was(text(mod.was))}',
            onPressed: () => d.set(section, field, mod.was),
          ),
        ],
      ),
  ];
  return lines.isEmpty
      ? null
      : MsButtonScope(
          size: MsButtonSize.small,
          dense: true,
          child: MsStack(gap: 8, children: lines),
        );
}

/// «on» / «off» for the defaults.
String onOff(BuildContext context, Object? v) =>
    v == true ? context.s.admin.defaultOn : context.s.admin.off.toLowerCase();

/// Masked value: «•••••••••••• 7f2a».
String masked(String? hint) => hint == null ? '' : '•••••••••••• $hint';
