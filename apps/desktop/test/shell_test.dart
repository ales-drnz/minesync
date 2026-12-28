// App frame: sidebar, navigation, connection status.
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/screens/first_run.dart';
import 'package:minesync_desktop/src/screens/server/server_screen.dart';
import 'package:minesync_desktop/src/screens/settings.dart';
import 'package:minesync_desktop/src/state/app_route.dart';
import 'package:minesync_desktop/src/shell/sidebar.dart';

import 'support/app_harness.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('the sidebar lists the servers and leads to their screens', (t) async {
    final s = testState();
    await pumpApp(t, s);
    expect(find.bySemanticsLabel(RegExp('^Survival')), findsWidgets);
    await t.tap(find.bySemanticsLabel(RegExp('^Creativo')).first);
    await t.pump();
    expect(s.route, const ServerRoute('creativo'));
    expect(find.byType(ServerScreen), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Impostazioni').first);
    await t.pump();
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('first run: no sidebar', (t) async {
    final s = testState(setup: (s) => s.debugSet(route: const FirstRunRoute()));
    await pumpApp(t, s);
    expect(find.byType(FirstRunScreen), findsOneWidget);
    expect(find.byType(AppSidebar), findsNothing);
  });

  testWidgets('English language from the preferences', (t) async {
    final s = testState();
    s.config.lang = 'en';
    await pumpApp(t, s);
    expect(find.bySemanticsLabel('Settings'), findsWidgets);
  });

  testWidgets('frame: golden', (t) async {
    await expectAppGolden(t, 'shell', testState());
  });
}
