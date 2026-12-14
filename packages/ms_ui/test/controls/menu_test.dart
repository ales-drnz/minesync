// Dropdown menu (MsMenuButton): items can also be chosen with the mouse.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

import 'support.dart';

void main() {
  testWidgets('a click on an item runs it and closes the menu', (t) async {
    var chosen = '';
    await t.pumpWidget(
      host(
        Align(
          alignment: Alignment.topRight,
          child: MsMenuButton(
            label: 'Altro',
            items: [
              MsMenuItem(label: 'Scarica', onSelected: () => chosen = 'scarica'),
              MsMenuItem(label: 'Forza e gioca (admin)', onSelected: () => chosen = 'forza'),
            ],
          ),
        ),
      ),
    );
    await t.tap(find.byType(MsButton));
    await t.pump();
    // on the item's text
    final label = find.byWidgetPredicate(
      (w) => w is PixelText && w.text == 'Forza e gioca (admin)',
    );
    // ignore: avoid_print
    await t.tapAt(t.getCenter(label));
    await t.pump();
    expect(chosen, 'forza');
    expect(find.bySemanticsLabel('Forza e gioca (admin)'), findsNothing);
    // a click outside the menu closes it without choosing anything
    chosen = '';
    await t.tap(find.byType(MsButton));
    await t.pump();
    await t.tapAt(const Offset(20, 500));
    await t.pump();
    expect(chosen, '');
    expect(find.bySemanticsLabel('Forza e gioca (admin)'), findsNothing);
  });
}
