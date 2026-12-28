// Long lists: only the rows near the screen are built, the others arrive while
// scrolling, up to the last one.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_hub_web/src/widgets/lazy_rows.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../support/harness.dart';
import '../support/server_fixtures.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('300 mods', (t) async {
    final s = serverState(
      setup: (a) {
        final l = a.modLists['survival']!;
        a.modLists['survival'] = ModList(
          n: l.n,
          chip: l.chip,
          bytes: l.bytes,
          mods: [
            for (var i = 0; i < 300; i++)
              ModInfo(file: 'mod-${1000 + i}.jar', size: 1 << 20, h: '${i + 1}'.padLeft(64, '0')),
          ],
        );
      },
    );
    await pumpHub(t, s, location: '/server/survival/mods');
    await settle(t);
    final rows = find.byType(MsListRow, skipOffstage: false);
    expect(rows, findsNWidgets(LazyRows.step));
    final p = Scrollable.of(t.element(rows.first), axis: Axis.vertical).position;
    for (var i = 0; i < 40; i++) {
      p.jumpTo(p.maxScrollExtent);
      await t.pump();
      await t.pump();
    }
    expect(rows, findsNWidgets(300));
  });
}
