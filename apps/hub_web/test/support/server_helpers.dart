// Helpers for the Server page tests: taps on off-screen elements, buttons by
// accessible label, notification text.
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

import 'harness.dart';

/// Button with the accessible label [label] (icons, «Copy …»).
Finder msButtonSem(String label) => find.byWidgetPredicate(
  (w) => w is MsButton && (w.semanticLabel ?? w.label) == label,
  description: 'pulsante [$label]',
);

/// Brings [f] into view, taps it and lets the animations finish.
Future<void> tapOn(WidgetTester t, Finder f) async {
  await t.ensureVisible(f.first);
  await t.pump();
  await t.tap(f.first);
  await settle(t);
}

/// The button [f] is disabled.
bool disabled(WidgetTester t, Finder f) => t.widget<MsButton>(f.first).onPressed == null;

/// Titles of the notifications shown.
List<String> toasts(WidgetTester t) => [
  for (final w in t.widgetList<MsToast>(find.byType(MsToast))) w.data.text,
];

/// Texts of the notifications shown (subtitles).
List<String?> toastTexts(WidgetTester t) => [
  for (final w in t.widgetList<MsToast>(find.byType(MsToast))) w.data.detail,
];
