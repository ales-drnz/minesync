// What a console line and a passing second cost: only the console reads a new
// line, only the times on screen change every second.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/l10n/l10n.dart';
import 'package:minesync_desktop/src/screens/session/session_console.dart';
import 'package:minesync_desktop/src/screens/session/session_panels.dart';
import 'package:minesync_desktop/src/screens/session/session_status.dart';
import 'package:minesync_desktop/src/shell/shell.dart';
import 'package:minesync_desktop/src/shell/sidebar.dart';
import 'package:minesync_desktop/src/state/app_route.dart';
import 'package:minesync_desktop/src/state/session_state.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support/app_harness.dart';
import 'support/rebuilds.dart';
import 'support/session_fixtures.dart';

void main() {
  setUpAll(loadFonts);

  SessionController longSession() => sampleSession(
    setup: (s) => s.debugSet(
      console: [
        for (var i = 0; i < 2000; i++)
          ConsoleEntry(at: at(18, 0), kind: ConsoleKind.info, level: 'INFO', text: 'line $i'),
      ],
    ),
  );

  testWidgets('a console line rebuilds the console only', (t) async {
    final s = longSession();
    await pumpApp(t, sessionAppState(s));
    final m = await rebuilds(() async {
      await s.send('say hello');
      await t.pump();
    });
    expect(m[MsConsole], 1);
    for (final w in [WidgetsApp, Shell, StatusPanel, SavesPanel]) {
      expect(m[w], isNull, reason: '$w');
    }
  });

  testWidgets('a console line rebuilds nothing on the other pages', (t) async {
    final s = longSession();
    await pumpApp(t, sessionAppState(s)..go(const HomeRoute()));
    final m = await rebuilds(() async {
      await s.send('say hello');
      await t.pump();
    });
    expect(total(m), 0);
  });

  testWidgets('a second changes the times, not the console', (t) async {
    await pumpApp(t, sessionAppState(longSession()));
    final m = await rebuilds(() => t.pump(const Duration(seconds: 1)));
    expect(total(m), inInclusiveRange(1, 100));
    expect(m[MsConsole], isNull);
  });

  testWidgets('phase changes still reach the rest of the app', (t) async {
    final s = sampleSession();
    final a = sessionAppState(s)..go(const HomeRoute());
    await pumpApp(t, a);
    var n = 0;
    a.addListener(() => n++);
    s.debugSet(phase: SessionPhase.stopping);
    expect(n, 1);
  });

  testWidgets('news from the hub leaves the root alone; the theme changes it', (t) async {
    final a = testState();
    await pumpApp(t, a);
    var m = await rebuilds(() async {
      a.debugSet(latencyMs: 90);
      await t.pump();
    });
    expect(m[WidgetsApp], isNull);
    expect(m[AppSidebar], 1);
    m = await rebuilds(() async {
      a.config.prefs['theme'] = 'light';
      a.debugSet();
      await t.pump();
    });
    expect(m[WidgetsApp], 1);
  });

  test('every line is read once; filter, search and language start again', () async {
    final s = longSession();
    final it = AppStrings(Lang.it);
    final l = ConsoleLines()..update(s, it, ConsoleFilter.all, '');
    final list = l.lines;
    final first = list.first;
    await s.send('say hello');
    l.update(s, it, ConsoleFilter.all, '');
    expect(l.lines, same(list));
    expect(l.lines.first, same(first));
    expect(l.lines, hasLength(2001));
    l.update(s, it, ConsoleFilter.all, 'HELLO');
    expect((l.lines.length, l.matches), (2001, 1));
    l.update(s, it, ConsoleFilter.warn, '');
    expect((l.lines.length, l.matches), (0, 0));
    l.update(s, AppStrings(Lang.en), ConsoleFilter.all, '');
    expect(l.lines, hasLength(2001));
  });

  test('when old lines are dropped the console follows', () async {
    final s = longSession();
    final it = AppStrings(Lang.it);
    final l = ConsoleLines()..update(s, it, ConsoleFilter.all, '');
    for (var i = 0; i < 201; i++) {
      await s.send('say $i');
    }
    l.update(s, it, ConsoleFilter.all, '');
    expect(l.lines, hasLength(s.console.length));
    expect(l.lines.first.text, s.console.first.text);
    expect(l.lines.first.text, isNot('line 0'));
  });
}
