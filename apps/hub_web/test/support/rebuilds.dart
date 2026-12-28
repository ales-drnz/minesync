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
