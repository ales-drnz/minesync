import 'package:minesync_guard/src/guard.dart';
import 'package:test/test.dart';

void main() {
  test('opzioni del guard', () {
    final o = GuardOptions.parse([
      '--grace',
      '2.5',
      '--grace-max',
      '300',
      '--parent-pid',
      '42',
      '--log',
      'g.log',
      '--cwd',
      '/srv',
      '--no-stdin-eof',
      '--',
      'java',
      '--grace',
      '-jar',
    ]);
    expect(o.grace, const Duration(milliseconds: 2500));
    expect(o.graceMax, const Duration(minutes: 5));
    expect(o.parentPid, 42);
    expect(o.logPath, 'g.log');
    expect(o.cwd, '/srv');
    expect(o.stdinEof, isFalse);
    expect(o.parentWatch, isTrue);
    expect(o.selfPdeathsig, isTrue);
    // dopo "--" tutto è del server, anche quel che sembra un'opzione
    expect(o.command, ['java', '--grace', '-jar']);
  });

  test('default: grazia di 60 s di silenzio, tetto di 10 minuti', () {
    expect(GuardOptions.parse(['--', 'x']).grace, const Duration(seconds: 60));
    expect(GuardOptions.parse(['--', 'x']).graceMax, const Duration(minutes: 10));
  });

  test('opzioni non valide', () {
    expect(() => GuardOptions.parse([]), throwsFormatException);
    expect(() => GuardOptions.parse(['--']), throwsFormatException);
    expect(() => GuardOptions.parse(['--boh', '--', 'x']), throwsFormatException);
    expect(() => GuardOptions.parse(['--grace']), throwsFormatException);
    expect(() => GuardOptions.parse(['--grace', '-1', '--', 'x']), throwsFormatException);
    expect(() => GuardOptions.parse(['--grace-max', '-1', '--', 'x']), throwsFormatException);
  });
}
