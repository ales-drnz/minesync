import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Widgets rebuilt while [action] runs, by type.
Future<Map<Type, int>> rebuilds(Future<void> Function() action) async {
  final out = <Type, int>{};
  debugOnRebuildDirtyWidget = (e, _) =>
      out.update(e.widget.runtimeType, (n) => n + 1, ifAbsent: () => 1);
  try {
    await action();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return out;
}

/// How many are in [m].
int total(Map<Type, int> m) => m.values.fold(0, (a, b) => a + b);

/// Rows of type [T] that exist below [of], on screen or not.
int built<T extends Widget>(Finder of) => find
    .descendant(of: of, matching: find.byType(T, skipOffstage: false), skipOffstage: false)
    .evaluate()
    .length;

/// Scrolls the list that holds [row] to its end, until nothing is added.
Future<void> scrollToEnd(WidgetTester t, Finder row) async {
  final p = Scrollable.of(t.element(row.first), axis: Axis.vertical).position;
  for (var i = 0; i < 40; i++) {
    p.jumpTo(p.maxScrollExtent);
    await t.pump();
    await t.pump();
    if (p.pixels == p.maxScrollExtent) return;
  }
}
