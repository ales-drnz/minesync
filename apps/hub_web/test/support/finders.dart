// Finding texts in tests: every visible text of ms_ui (texts, buttons, rows,
// chips) ends in one Text, so each counts once.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

/// Visible text [text] (exact string or RegExp).
Finder msText(Pattern text) => find.byWidgetPredicate((w) {
  if (w is! Text) return false;
  // without the room for new lines in an address
  final t = (w.data ?? w.textSpan!.toPlainText()).replaceAll('\u200B', '');
  return text is String ? t == text : text.allMatches(t).isNotEmpty;
}, description: 'testo "$text"');

/// Visible text that contains [part].
Finder msTextContaining(String part) => msText(RegExp(RegExp.escape(part)));

/// Button with the label [label].
Finder msButton(String label) => find.byWidgetPredicate(
  (w) => w is MsButton && w.label == label,
  description: 'pulsante "$label"',
);

/// Text box with the name [name].
Finder msInput(String name) => find.byWidgetPredicate(
  (w) => w is MsTextInput && (w.semanticLabel ?? w.label ?? w.placeholder) == name,
  description: 'campo "$name"',
);

/// State in a word, with its colour.
Finder msState(String label) => find.byWidgetPredicate(
  (w) => w is MsStateMark && w.label == label,
  description: 'stato "$label"',
);

/// Chip with the label [label].
Finder msChip(String label) =>
    find.byWidgetPredicate((w) => w is MsChip && w.label == label, description: 'chip "$label"');
