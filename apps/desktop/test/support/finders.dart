// Finders for design system text in tests: MsText (also with bold parts),
// buttons, eyebrows and code, by exact or partial text.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

String? _textOf(Widget w) => switch (w) {
  MsText(:final spans?) => spans.map((s) => s.text).join(),
  MsText(:final text) => text,
  MsButton(:final label?) => label,
  MsEyebrow(:final text) || MsCode(:final text) => text,
  MsFieldError(:final message) => message,
  MsDialog(:final title) => title,
  MsSwitch(:final label?) => label,
  _ => null,
};

/// Design system widget with the text [text] (exact string or RegExp).
Finder msText(Pattern text) => find.byWidgetPredicate((w) {
  final t = _textOf(w);
  if (t == null) return false;
  return text is String ? t == text : text.allMatches(t).isNotEmpty;
}, description: 'testo "$text"');

/// Design system widget whose text contains [part].
Finder msTextContaining(String part) => msText(RegExp(RegExp.escape(part)));

/// Short data as labels ([MsMeta]) with exactly [items], in order.
Finder msMeta(List<String> items) => find.byWidgetPredicate(
  (w) => w is MsMeta && w.items.join('\n') == items.join('\n'),
  description: 'etichette $items',
);

/// Button with the label [label].
Finder msButton(String label) => find.byWidgetPredicate(
  (w) => w is MsButton && w.label == label,
  description: 'pulsante "$label"',
);
