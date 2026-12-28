// What opens over the page: dialogs, confirmations, toasts and tooltips.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

import '../support/golden.dart';

/// A page with a navigator, and the context of what is in it.
Future<BuildContext> _page(WidgetTester t, {bool still = false}) async {
  setView(t);
  late BuildContext inside;
  await t.pumpWidget(
    MsTheme(
      data: const MsThemeData(),
      child: WidgetsApp(
        color: const Color(0xff000000),
        pageRouteBuilder: <T>(settings, builder) =>
            PageRouteBuilder<T>(settings: settings, pageBuilder: (c, _, _) => builder(c)),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(disableAnimations: still),
          child: ToastScope(closeLabel: 'Close', child: child!),
        ),
        home: Builder(
          builder: (c) {
            inside = c;
            return const SizedBox.expand();
          },
        ),
      ),
    ),
  );
  return inside;
}

Future<void> _key(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyEvent(key);
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadMsFonts);

  const steps = [
    MsConfirmStep(
      title: 'Force the server?',
      body: MsText('bob is playing.'),
      cancelLabel: 'Cancel',
      confirmLabel: 'Go on',
    ),
    MsConfirmStep(
      title: 'Force and play?',
      body: MsText('This cannot be undone.'),
      cancelLabel: "Don't force",
      confirmLabel: 'Force and play',
      tone: MsDialogTone.danger,
    ),
  ];

  testWidgets('confirmation: the safe button has the focus', (t) async {
    final context = await _page(t);
    bool? answer;
    unawaited(showMsConfirm(context: context, steps: steps).then((v) => answer = v));
    await t.pumpAndSettle();
    await _key(t, LogicalKeyboardKey.enter);
    expect(answer, isFalse);
    expect(find.text('Force the server?'), findsNothing);
  });

  testWidgets('confirmation: two steps, Esc goes back one, then closes', (t) async {
    final context = await _page(t);
    bool? answer;
    unawaited(showMsConfirm(context: context, steps: steps).then((v) => answer = v));
    await t.pumpAndSettle();
    await t.tap(find.text('Go on'));
    await t.pumpAndSettle();
    expect(find.text('Force and play?'), findsOneWidget);
    await _key(t, LogicalKeyboardKey.escape);
    expect(find.text('Force the server?'), findsOneWidget);
    expect(answer, isNull);
    await t.tap(find.text('Go on'));
    await t.pumpAndSettle();
    await t.tap(find.text('Force and play'));
    await t.pumpAndSettle();
    expect(answer, isTrue);

    answer = null;
    unawaited(showMsConfirm(context: context, steps: steps).then((v) => answer = v));
    await t.pumpAndSettle();
    await _key(t, LogicalKeyboardKey.escape);
    expect(answer, isFalse);
  });

  testWidgets('confirmation with a name to type', (t) async {
    final context = await _page(t);
    bool? answer;
    unawaited(
      showMsConfirm(
        context: context,
        steps: const [
          MsConfirmStep(
            title: 'Delete Survival?',
            body: MsText('Every version goes.'),
            cancelLabel: 'Cancel',
            confirmLabel: 'Delete',
            tone: MsDialogTone.danger,
            typed: MsTypedName(expected: 'Survival', label: 'Name of the server'),
          ),
        ],
      ).then((v) => answer = v),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(answer, isNull);
    await t.enterText(find.byType(EditableText), 'Survival');
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(answer, isTrue);
  });

  testWidgets('toast: leaves by itself, the next one takes its place', (t) async {
    final context = await _page(t);
    toast(context, 'Saved');
    await t.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    toast(context, 'Copied');
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Copied'), findsOneWidget);
    expect(find.text('Saved'), findsNothing);
    await t.pump(const Duration(milliseconds: 2700));
    await t.pumpAndSettle();
    expect(find.text('Copied'), findsNothing);
  });

  testWidgets('toast: an error stays until closed, Undo acts', (t) async {
    final context = await _page(t);
    toast(context, 'Not saved', error: true);
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(find.text('Not saved'), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.text('Not saved'), findsNothing);
    var undone = 0;
    toast(context, 'Pattern removed', actionLabel: 'Undo', onAction: () => undone++);
    await t.pumpAndSettle();
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('Pattern removed'), findsNothing);
  });

  testWidgets('toast: stays while it has the pointer', (t) async {
    final context = await _page(t);
    toast(context, 'Saved');
    await t.pumpAndSettle();
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(find.text('Saved')));
    await t.pump(const Duration(seconds: 10));
    expect(find.text('Saved'), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(find.text('Saved'), findsNothing);
    await mouse.removePointer();
  });

  testWidgets('copyText: says what happened', (t) async {
    final context = await _page(t);
    final got = <String>[];
    await copyText(
      context,
      'survival.internal',
      done: 'Copied',
      failed: 'Not copied',
      write: (s) async {
        got.add(s);
        return true;
      },
    );
    await t.pumpAndSettle();
    expect(got, ['survival.internal']);
    expect(find.text('Copied'), findsOneWidget);
    if (!context.mounted) return;
    await copyText(context, 'x', done: 'Copied', failed: 'Not copied', write: (_) async => false);
    await t.pumpAndSettle();
    expect(find.text('Not copied'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
  });

  testWidgets('tooltip: after half a second, gone with Esc', (t) async {
    await show(t, const MsTooltip(message: 'Copy address', child: SizedBox(width: 40, height: 40)));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(600, 600));
    await mouse.moveTo(const Offset(20, 20));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Copy address'), findsNothing);
    await t.pump(const Duration(milliseconds: 200));
    await t.pumpAndSettle();
    expect(find.text('Copy address'), findsOneWidget);
    await _key(t, LogicalKeyboardKey.escape);
    expect(find.text('Copy address'), findsNothing);
    await mouse.removePointer();
  });

  testWidgets('reduced motion: a dialog is there at once', (t) async {
    final context = await _page(t, still: true);
    showMsConfirm(context: context, steps: steps).ignore();
    await t.pump();
    await t.pump();
    expect(find.text('Force the server?'), findsOneWidget);
    expect(t.hasRunningAnimations, isFalse);
  });
}
