// The app with a dialog open above it, for the tests of the dialogs.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:ms_ui/ms_ui.dart';

import 'app_harness.dart';

BuildContext dialogContext(WidgetTester t) => t.element(find.byType(MsSidebar));

AppState dialogApp({SessionController? session, SessionRoute? route}) => testState(
  setup: (a) {
    a.debugSetSession(session);
    if (route != null) a.debugSet(route: route);
  },
);

Future<void> settleDialog(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

/// Golden with a dialog opened by [open].
Future<void> dialogGolden(
  WidgetTester t,
  String name,
  void Function(BuildContext) open, {
  AppState? state,
  Future<void> Function(WidgetTester)? then,
}) async {
  var opened = false;
  await expectAppGolden(
    t,
    'dialog_$name',
    state ?? dialogApp(),
    prepare: (t) async {
      if (!opened) {
        opened = true;
        open(dialogContext(t));
        await settleDialog(t);
        await then?.call(t);
      }
      await settleDialog(t);
    },
  );
}
