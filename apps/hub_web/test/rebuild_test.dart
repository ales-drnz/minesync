// The root of the app is rebuilt for the language, the theme and the hub name,
// not at every answer of the hub.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_hub_web/src/state/hub_state.dart';

import 'support/harness.dart';
import 'support/rebuilds.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('news from the hub leaves the root alone; the theme changes it', (t) async {
    final s = testState();
    await pumpHub(t, s);
    var m = await rebuilds(() async {
      s.debugSet(latencyMs: 40);
      await t.pump();
    });
    expect(m[WidgetsApp], isNull);
    m = await rebuilds(() async {
      s.setTheme(ThemeChoice.dark);
      await t.pump();
    });
    expect(m[WidgetsApp], 1);
  });
}
