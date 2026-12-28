// Server page texts: the two languages differ, plurals.
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_hub_web/src/l10n/l10n.dart';
import 'package:ms_protocol/ms_protocol.dart';

void main() {
  test('IT and EN differ in every area of the Server page', () {
    final it = WebStrings(Lang.it).server;
    final en = WebStrings(Lang.en).server;
    expect(it.statsTitle, isNot(en.statsTitle));
    expect(it.history.emptyTitle, isNot(en.history.emptyTitle));
    expect(it.admin.dangerTitle, isNot(en.admin.dangerTitle));
    String lead(int n) => en.playersLead(n, 0, 0, null, whitelist: false);
    expect(lead(1), startsWith('1 player,'));
    expect(lead(2), startsWith('2 players,'));
  });

  test('retention rules in a sentence', () {
    final h = WebStrings(Lang.it).server.history;
    expect(h.rules(const HistorySettings(keepLast: 5, keepHours: 0, keepDays: 0)), [
      'sempre le ultime 5 versioni',
    ]);
  });
}
