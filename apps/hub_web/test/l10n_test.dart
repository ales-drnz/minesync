// Texts of the web hub alone. Those shared with the app are tested in ms_l10n.
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_hub_web/src/l10n/l10n.dart';

void main() {
  test('the two languages really differ', () {
    final it = WebStrings(Lang.it);
    final en = WebStrings(Lang.en);
    expect(it.shell.adminOnlyTitle, isNot(en.shell.adminOnlyTitle));
    expect(it.overview.title, isNot(en.overview.title));
    expect(it.download.lead, isNot(en.download.lead));
    expect(it.lock.free, isNot(en.lock.free));
  });
}
