// What can be pressed: buttons, keys, groups, choices, slider and menus, with
// the pointer, the keyboard and a screen reader.
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

import '../support/golden.dart';

Future<void> _key(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyEvent(key);
  await t.pumpAndSettle();
}

/// Holds a value for the controls that are driven from outside.
class _Held<T> extends StatefulWidget {
  const _Held(this.value, this.builder);

  final T value;
  final Widget Function(T value, ValueChanged<T> change) builder;

  @override
  State<_Held<T>> createState() => _HeldState<T>();
}

class _HeldState<T> extends State<_Held<T>> {
  late T value = widget.value;

  @override
  Widget build(BuildContext context) => widget.builder(value, (v) => setState(() => value = v));
}

const _tab = LogicalKeyboardKey.tab;
const _right = LogicalKeyboardKey.arrowRight;
const _down = LogicalKeyboardKey.arrowDown;

void main() {
  setUpAll(loadMsFonts);
  const mouse = TargetPlatformVariant({TargetPlatform.linux});
  const touch = TargetPlatformVariant({TargetPlatform.android});

  group('button', () {
    testWidgets('pointer, Enter and Space press it; disabled does nothing', (t) async {
      var n = 0;
      await show(t, MsButton(label: 'Update', onPressed: () => n++));
      await t.tap(find.text('Update'));
      await _key(t, _tab);
      await _key(t, LogicalKeyboardKey.enter);
      await _key(t, LogicalKeyboardKey.space);
      expect(n, 3);
      await show(t, const MsButton(label: 'Update', onPressed: null));
      await t.tap(find.text('Update'), warnIfMissed: false);
      expect(n, 3);
      expect(
        t.getSemantics(find.text('Update')),
        isSemantics(label: 'Update', isButton: true, hasEnabledState: true, isEnabled: false),
      );
    });

    testWidgets('loading keeps its width and cannot be pressed', (t) async {
      var n = 0;
      Widget b({required bool loading}) => Wrap(
        children: [
          for (final icon in [null, MsIcons.folder])
            MsButton(label: 'Update', icon: icon, loading: loading, onPressed: () => n++),
        ],
      );
      await show(t, b(loading: false));
      final before = [for (final e in find.byType(MsButton).evaluate()) e.size!.width];
      await show(t, b(loading: true));
      final after = [for (final e in find.byType(MsButton).evaluate()) e.size!.width];
      expect(after, [for (final w in before) moreOrLessEquals(w, epsilon: 4)]);
      await t.tap(find.text('Update').first, warnIfMissed: false);
      expect(n, 0);
    });

    testWidgets('sizes for a mouse', (t) async {
      await show(
        t,
        Wrap(
          children: [
            MsButton(label: 'Medium', onPressed: () {}),
            MsButton(label: 'Small', size: MsButtonSize.small, onPressed: () {}),
            MsButton(label: 'Primary', variant: MsButtonVariant.primary, onPressed: () {}),
            MsButton.icon(icon: MsIcons.copy, label: 'Copy', onPressed: () {}),
          ],
        ),
      );
      expect([for (final e in find.byType(MsButton).evaluate()) e.size!.height], [40, 32, 56, 40]);
    }, variant: mouse);

    testWidgets('every target is 48 or more on touch', (t) async {
      await show(
        t,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MsButton(label: 'Medium', onPressed: () {}),
            MsButton(label: 'Small', size: MsButtonSize.small, onPressed: () {}),
            MsButton.icon(icon: MsIcons.copy, label: 'Copy', onPressed: () {}),
            MsKey(label: 'Play', onPressed: () {}),
            MsSwitch(value: true, onChanged: (_) {}, semanticLabel: 'Alerts'),
            MsSegmented<int>(
              semanticLabel: 'Kind',
              value: 0,
              onChanged: (_) {},
              segments: const [
                MsSegment(value: 0, label: 'All'),
                MsSegment(value: 1, label: 'Saves'),
              ],
            ),
            MsTabs<int>(
              semanticLabel: 'Sections',
              value: 0,
              onChanged: (_) {},
              tabs: const [
                MsTab(value: 0, label: 'A'),
                MsTab(value: 1, label: 'B'),
              ],
            ),
            MsCheckbox(value: false, label: 'Alerts', onChanged: (_) {}),
            MsNavItem(label: 'Home', icon: MsIcons.home, onPressed: () {}),
            MsMenu(
              label: 'More',
              items: [MsMenuItem(label: 'Open', onSelected: () {})],
            ),
            MsSelect<int>(
              value: 0,
              onChanged: (_) {},
              semanticLabel: 'Sort',
              options: const [MsSelectOption(value: 0, label: 'Zero')],
              width: 200,
            ),
            SizedBox(
              width: 200,
              child: MsSlider(value: 2, min: 0, max: 4, semanticLabel: 'Memory', onChanged: (_) {}),
            ),
          ],
        ),
        size: const Size(400, 1200),
      );
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    }, variant: touch);
  });

  testWidgets('key: pressed goes down, disabled does nothing', (t) async {
    var n = 0;
    await show(t, MsKey(label: 'Play', onPressed: () => n++));
    final at = t.getTopLeft(find.text('Play'));
    final g = await t.startGesture(t.getCenter(find.byType(MsKey)));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('Play')).dy, greaterThan(at.dy));
    await g.up();
    await t.pumpAndSettle();
    expect(n, 1);
    expect(t.getTopLeft(find.text('Play')), at);
    await show(t, const MsKey(label: 'Play', onPressed: null));
    await t.tap(find.byType(MsKey), warnIfMissed: false);
    expect(n, 1);
  });

  testWidgets('segmented: one tab stop, arrows choose and skip the disabled', (t) async {
    final before = FocusNode(), after = FocusNode();
    addTearDown(before.dispose);
    addTearDown(after.dispose);
    var got = 0;
    await show(
      t,
      Row(
        children: [
          MsButton(label: 'Before', focusNode: before, onPressed: () {}),
          _Held<int>(
            0,
            (v, change) => MsSegmented<int>(
              value: v,
              semanticLabel: 'Kind',
              onChanged: (x) => change(got = x),
              segments: const [
                MsSegment(value: 0, label: 'All'),
                MsSegment(value: 1, label: 'Saves', enabled: false),
                MsSegment(value: 2, label: 'Restores'),
              ],
            ),
          ),
          MsButton(label: 'After', focusNode: after, onPressed: () {}),
        ],
      ),
    );
    before.requestFocus();
    await t.pump();
    await _key(t, _tab);
    expect(before.hasFocus, isFalse);
    await _key(t, _right);
    expect(got, 2);
    await _key(t, _tab);
    expect(after.hasFocus, isTrue);
    expect(
      t.getSemantics(find.text('Restores')),
      isSemantics(label: 'Restores', isInMutuallyExclusiveGroup: true, isFocusable: true),
    );
  });

  testWidgets('segmented: what does not fit goes on rows of equal pieces', (t) async {
    Future<List<Rect>> pieces(double width, int n, {double textScale = 1}) async {
      await show(
        t,
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: MsSegmented<int>(
              value: 0,
              semanticLabel: 'Kind',
              onChanged: (_) {},
              segments: [for (var i = 0; i < n; i++) MsSegment(value: i, label: 'Restores $i')],
            ),
          ),
        ),
        textScale: textScale,
      );
      expect(find.byType(Scrollable), findsNothing);
      return [for (var i = 0; i < n; i++) t.getRect(find.byType(MsPressable).at(i))];
    }

    List<int> rows(List<Rect> r) {
      final tops = [for (final p in r) p.top];
      return [
        for (final top in {...tops}) tops.where((x) => x == top).length,
      ];
    }

    expect(rows(await pieces(600, 4)), [4]);
    final four = await pieces(300, 4);
    expect(rows(four), [2, 2]);
    expect({for (final p in four) p.width}, {148});
    expect(rows(await pieces(400, 5)), [3, 2]);
    expect(rows(await pieces(300, 3)), [1, 1, 1]);
    expect(rows(await pieces(300, 4, textScale: 2)), [1, 1, 1, 1]);
  });

  testWidgets('tabs: arrows move, the chosen one is selected', (t) async {
    var got = 0;
    await show(
      t,
      _Held<int>(
        0,
        (v, change) => MsTabs<int>(
          semanticLabel: 'Sections',
          value: v,
          onChanged: (x) => change(got = x),
          tabs: const [
            MsTab(value: 0, label: 'Overview'),
            MsTab(value: 1, label: 'Mods', count: '42'),
          ],
        ),
      ),
    );
    await _key(t, _tab);
    await _key(t, _right);
    expect(got, 1);
    expect(t.getSemantics(find.text('Mods')), isSemantics(isSelected: true));
    expect(t.getSemantics(find.text('Overview')), isSemantics(isSelected: false));
    await t.tap(find.text('Overview'));
    expect(got, 0);
  });

  testWidgets('switch, checkbox: pressed anywhere on the row, state in words', (t) async {
    final got = <bool>[];
    await show(
      t,
      SizedBox(
        width: 400,
        child: MsList(
          children: [
            MsCheckbox(value: false, label: 'Alerts', onChanged: got.add),
            MsSwitch(value: true, semanticLabel: 'Bot', onChanged: got.add),
          ],
        ),
      ),
    );
    await t.tapAt(t.getTopRight(find.byType(MsCheckbox)) + const Offset(-30, 30));
    await t.tap(find.byType(MsSwitch));
    expect(got, [true, false]);
    expect(
      t.getSemantics(find.byType(MsCheckbox)),
      isSemantics(label: 'Alerts', hasCheckedState: true, isChecked: false),
    );
    expect(
      t.getSemantics(find.byType(MsSwitch)),
      isSemantics(label: 'Bot', hasToggledState: true, isToggled: true),
    );
  });

  testWidgets('radio: arrows choose', (t) async {
    var got = 0;
    await show(
      t,
      SizedBox(
        width: 400,
        child: _Held<int>(
          0,
          (v, change) => MsRadioGroup<int>(
            semanticLabel: 'Loader',
            value: v,
            onChanged: (x) => change(got = x),
            options: const [
              MsRadioOption(value: 0, label: 'Fabric'),
              MsRadioOption(value: 1, label: 'Paper', enabled: false),
              MsRadioOption(value: 2, label: 'Forge'),
            ],
          ),
        ),
      ),
    );
    await _key(t, _tab);
    await _key(t, _down);
    expect(got, 2);
    await t.tap(find.text('Paper'), warnIfMissed: false);
    expect(got, 2);
    await t.tap(find.text('Fabric'));
    expect(got, 0);
  });

  testWidgets('slider: keys, pointer and a screen reader', (t) async {
    double got = 4;
    await show(
      t,
      SizedBox(
        width: 300,
        child: _Held<double>(
          4,
          (v, change) => MsSlider(
            value: v,
            min: 0,
            max: 8,
            semanticLabel: 'Memory',
            onChanged: (x) => change(got = x),
          ),
        ),
      ),
    );
    await _key(t, _tab);
    await _key(t, _right);
    expect(got, greaterThan(4));
    await _key(t, LogicalKeyboardKey.home);
    expect(got, 0);
    await _key(t, LogicalKeyboardKey.end);
    expect(got, 8);
    await t.tapAt(t.getCenter(find.byType(MsSlider)));
    expect(got, closeTo(4, 1));
    final data = t.getSemantics(find.byType(MsSlider)).getSemanticsData();
    expect(data.flagsCollection.isSlider, isTrue);
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.value, isNotEmpty);
  });

  testWidgets('menu: keys, letters, Esc gives the focus back', (t) async {
    final got = <String>[];
    await show(
      t,
      MsMenu(
        label: 'More',
        items: [
          MsMenuItem(label: 'Download', onSelected: () => got.add('d')),
          const MsMenuItem(label: 'Upload', onSelected: null),
          MsMenuItem(label: 'Remove', danger: true, onSelected: () => got.add('r')),
        ],
      ),
    );
    await _key(t, _tab);
    await _key(t, LogicalKeyboardKey.enter);
    expect(find.text('Download'), findsOneWidget);
    await _key(t, _down);
    await _key(t, LogicalKeyboardKey.enter);
    expect(got, ['r'], reason: 'the disabled one is skipped');
    expect(find.text('Download'), findsNothing);
    await _key(t, LogicalKeyboardKey.enter);
    await _key(t, LogicalKeyboardKey.escape);
    expect(find.text('Download'), findsNothing);
    await _key(t, LogicalKeyboardKey.enter);
    expect(find.text('Download'), findsOneWidget, reason: 'the button has the focus again');
    await t.tapAt(const Offset(1100, 800));
    await t.pumpAndSettle();
    expect(find.text('Download'), findsNothing);
    expect(got, ['r']);
  });

  testWidgets('menu: items that go away while it is open', (t) async {
    final got = <String>[];
    var items = [
      MsMenuItem(label: 'Download', onSelected: () => got.add('d')),
      MsMenuItem(label: 'Upload', onSelected: () => got.add('u')),
      MsMenuItem(label: 'Remove', onSelected: () => got.add('r')),
    ];
    late StateSetter set;
    await show(
      t,
      StatefulBuilder(
        builder: (context, s) {
          set = s;
          return MsMenu(label: 'More', items: items);
        },
      ),
    );
    await _key(t, _tab);
    await _key(t, LogicalKeyboardKey.enter);
    await _key(t, LogicalKeyboardKey.end);
    // the chosen one moves: it stays chosen
    set(() => items = items.sublist(1));
    await t.pumpAndSettle();
    await _key(t, LogicalKeyboardKey.enter);
    expect(got, ['r']);
    await _key(t, LogicalKeyboardKey.enter);
    await _key(t, LogicalKeyboardKey.end);
    // it goes away: nothing is chosen in its place
    set(() => items = items.sublist(0, 1));
    await t.pumpAndSettle();
    await _key(t, LogicalKeyboardKey.enter);
    expect(got, ['r']);
    await _key(t, _down);
    await _key(t, LogicalKeyboardKey.enter);
    expect(got, ['r', 'u']);
  });

  testWidgets('select: opens on the chosen one, chooses with the keyboard', (t) async {
    var got = 'b';
    await show(
      t,
      _Held<String>(
        'b',
        (v, change) => MsSelect<String>(
          value: v,
          width: 240,
          label: 'Sort',
          onChanged: (x) => change(got = x),
          options: const [
            MsSelectOption(value: 'a', label: 'Relevance'),
            MsSelectOption(value: 'b', label: 'Downloads'),
            MsSelectOption(value: 'c', label: 'Updated'),
          ],
        ),
      ),
    );
    await _key(t, _tab);
    await _key(t, LogicalKeyboardKey.enter);
    await _key(t, _down);
    await _key(t, LogicalKeyboardKey.enter);
    expect(got, 'c');
    expect(find.text('Updated'), findsOneWidget);
  });

  testWidgets('navigation item: a button, selected when it is the page', (t) async {
    var n = 0;
    await show(
      t,
      SizedBox(
        width: 240,
        child: MsNavItem(label: 'Home', icon: MsIcons.home, current: true, onPressed: () => n++),
      ),
    );
    await t.tap(find.text('Home'));
    expect(n, 1);
    expect(
      t.getSemantics(find.byType(MsNavItem)),
      isSemantics(label: 'Home', isButton: true, isSelected: true),
    );
  });

  testWidgets('navigation item: what is at the right never breaks a word', (t) async {
    for (final (width, below) in [(240.0, false), (160.0, true)]) {
      await show(
        t,
        SizedBox(
          width: width,
          child: MsNavItem(
            label: 'Telegram',
            icon: MsIcons.home,
            trailing: const MsText('disattivato'),
            onPressed: () {},
          ),
        ),
      );
      final label = t.renderObject<RenderBox>(find.text('Telegram'));
      expect(label.size.width, greaterThanOrEqualTo(label.getMinIntrinsicWidth(double.infinity)));
      final title = t.getRect(find.text('Telegram')), figure = t.getRect(find.text('disattivato'));
      expect(figure.top >= title.bottom, below);
    }
  });
}
