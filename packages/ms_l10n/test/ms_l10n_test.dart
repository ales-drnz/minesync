import 'dart:io';

import 'package:ms_l10n/ms_l10n.dart';
import 'package:test/test.dart';

void main() {
  test('the CLI writes sizes as the app does: MB, never MiB', () {
    expect(Strings.of(Lang.it).cliProgress('Download', 1536, 300 << 20), contains('300 MB'));
    for (final l in Lang.values) {
      expect(Strings.of(l).cliUsage, isNot(contains('iB')));
    }
  });

  test('le due lingue sono diverse e complete', () {
    final it = Strings.of(Lang.it);
    final en = Strings.of(Lang.en);
    expect(it.errStaleBase, isNot(en.errStaleBase));
    expect(en.cliKept(1, 'a'), startsWith('1 file could'));
    expect(en.cliKept(2, 'a'), startsWith('2 files could'));
  });

  test('ogni avviso e allarme della sessione ha un testo, mai il codice', () {
    // the codes are read from the session source: a new one without a text
    // makes the test fail
    final src = File('../ms_session/lib/src/session.dart').readAsStringSync();
    final warnings = {for (final m in RegExp(r"SessionWarning\('(\w+)'").allMatches(src)) m[1]!};
    final alerts = {for (final m in RegExp(r"SessionAlert\('(\w+)'").allMatches(src)) m[1]!};
    expect(warnings, contains('saveFailed'));
    for (final lang in Lang.values) {
      final s = Strings.of(lang);
      for (final c in warnings) {
        expect(s.playWarning(c), isNot(contains(c)), reason: '$lang $c');
      }
      for (final c in alerts) {
        expect(s.playAlert(c), isNot(contains(c)), reason: '$lang $c');
      }
    }
  });
}
