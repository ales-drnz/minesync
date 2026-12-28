// The desktop screens with the keyboard only: Tab reaches every control, in the
// order of the page and with its focus in sight.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:ms_ui/ms_ui.dart';

import 'first_run_test.dart' show firstRunState;
import 'history_test.dart' show historyState;
import 'home_test.dart' show homeState;
import 'modpack_test.dart' show modState;
import 'new_server_test.dart' show nsState;
import 'server_test.dart' show serverState;
import 'support/app_harness.dart';
import 'support/finders.dart';
import 'support/session_fixtures.dart';

/// The control that has the focus, null on none.
Element? _focused() {
  final at = FocusManager.instance.primaryFocus?.context;
  if (at == null) return null;
  Element? found;
  bool control(Element e) => e.widget is MsPressable || e.widget is MsTextInput;
  if (control(at as Element)) return at;
  at.visitAncestorElements((e) {
    if (control(e)) found = e;
    return found == null;
  });
  return found;
}

String _name(Element e) {
  final texts = <String>[];
  void visit(Element c) {
    if (c.widget case final Text t) texts.add(t.data ?? t.textSpan!.toPlainText());
    c.visitChildren(visit);
  }

  visit(e);
  final r = _rect(e);
  return '${texts.take(2).join(' ')} (${r.left.round()}, ${r.top.round()})';
}

Rect _rect(Element e) {
  final box = e.renderObject! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

bool _inMenu(Element e) {
  var found = false;
  e.visitAncestorElements((a) => !(found = a.widget is MsSelect) && a.widget is! MsPane);
  return found;
}

/// Title bar, navigation or page.
int _zone(Element e) {
  final r = _rect(e);
  return r.top < 56 ? 0 : (r.left < 272 ? 1 : 2);
}

/// What Tab reaches, from the first control until it starts again.
Future<List<Element>> _walk(WidgetTester t) async {
  final reached = <Element>[];
  final inside = find.byType(MsPressable);
  for (var i = 0; i < 400; i++) {
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump(const Duration(milliseconds: 20));
    final e = _focused();
    if (e == null) continue;
    if (reached.contains(e)) break;
    reached.add(e);
    // a menu is a field, with the line of the fields under it
    if (e.widget is MsPressable && !_inMenu(e)) {
      final shown = find.descendant(
        of: find.byElementPredicate((x) => x == e),
        matching: find.byWidgetPredicate((w) => w is MsSurface && w.focused),
      );
      expect(shown, findsWidgets, reason: 'the focus on ${_name(e)} cannot be seen');
    }
  }
  final missing = [
    for (final e in inside.evaluate())
      if (e.widget case final MsPressable p when p.enabled && p.onPressed != null && p.focusable)
        // in a group the arrows move from the piece that Tab reaches
        if (!reached.contains(e) && !(p.focusNode?.skipTraversal ?? false)) _name(e),
  ];
  expect(missing, isEmpty, reason: 'out of reach of Tab');
  final zones = reached.map(_zone).toList();
  var changes = 0;
  for (var i = 0; i < zones.length; i++) {
    if (zones[i] != zones[(i + 1) % zones.length]) changes++;
  }
  expect(changes, zones.toSet().length, reason: reached.map(_name).join(', '));
  return reached;
}

void main() {
  setUpAll(loadFonts);

  final screens = <String, AppState Function()>{
    'first run': firstRunState,
    'home': homeState,
    'server': serverState,
    'history': historyState,
    'mods': modState,
    'players pack': () => modState(client: true),
    'session': () => sessionAppState(sampleSession()),
    for (final step in [NsStep.origin, NsStep.version, NsStep.mods, NsStep.eula])
      'new server, ${step.name}': () => nsState(step: step),
    'settings': () => testState(setup: (s) => s.debugSet(route: const SettingsRoute())),
  };
  for (final MapEntry(key: name, value: state) in screens.entries) {
    testWidgets('$name: Tab reaches every control', (t) async {
      await pumpApp(t, state(), size: const Size(1280, 2400));
      await t.pump(const Duration(seconds: 1));
      await _walk(t);
    });
  }

  testWidgets('a dialog keeps the focus, Esc closes it and gives it back', (t) async {
    await pumpApp(t, historyState());
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    final button = msButton('Ripristina #56…').evaluate().single;
    bool onButton() => _focused()?.findAncestorWidgetOfExactType<MsButton>() == button.widget;
    for (var i = 0; i < 60 && !onButton(); i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
    }
    expect(onButton(), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump(const Duration(seconds: 1));
    for (var i = 0; i < 6; i++) {
      expect(_focused()?.findAncestorWidgetOfExactType<MsDialog>(), isNotNull);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
    }
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(MsDialog), findsNothing);
    expect(_focused()?.findAncestorWidgetOfExactType<MsButton>()?.label, 'Ripristina #56…');
  });

  testWidgets('Enter opens a server from the navigation', (t) async {
    final s = homeState();
    await pumpApp(t, s);
    for (var i = 0; i < 60; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      final e = _focused();
      if (e != null && _zone(e) == 1 && _name(e).startsWith('Creativo')) break;
    }
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump(const Duration(seconds: 1));
    expect(s.route, isA<ServerRoute>());
  });
}
