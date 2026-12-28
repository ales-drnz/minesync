// Finders by what is written on the screen, by exact or partial text.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

/// Text on the screen equal to [text], or that matches it if it is a [RegExp].
/// The bold parts of a line count as one text.
Finder msText(Pattern text) => find.byWidgetPredicate((w) {
  if (w is! Text) return false;
  // without the room for new lines in an address
  final t = (w.data ?? w.textSpan!.toPlainText()).replaceAll('\u200B', '');
  return text is String ? t == text : text.allMatches(t).isNotEmpty;
}, description: 'text "$text"');

/// Text on the screen that contains [part].
Finder msTextContaining(String part) => msText(RegExp(RegExp.escape(part)));

/// Line of short facts, in this order.
Finder msMeta(List<String> items) => msText(items.join(', '));

/// Button with the label [label].
Finder msButton(String label) => find.byWidgetPredicate(
  (w) => w is MsButton && w.label == label || w is MsKey && w.label == label,
  description: 'button "$label"',
);

/// State of a server or of a session, with its icon.
Finder msState(String label) => find.byWidgetPredicate(
  (w) => w is MsStateMark && w.label == label,
  description: 'state "$label"',
);
