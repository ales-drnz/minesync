// Console line splitting: same lines as LineSplitter, with bounded memory.
import 'dart:convert';
import 'dart:math';

import 'package:minesync_guard/src/lines.dart';
import 'package:test/test.dart';

void main() {
  Future<List<String>> split(Iterable<String> chunks, {int max = maxLineLength}) =>
      Stream.fromIterable(chunks).transform(BoundedLineSplitter(max: max)).toList();

  test('same lines as LineSplitter, however the text is cut into chunks', () async {
    final rnd = Random(5);
    const alphabet = ['a', 'è', '😀', '\n', '\r', '\r\n', ' '];
    for (var round = 0; round < 500; round++) {
      final chunks = [
        for (var i = 0; i < 6; i++)
          [for (var k = rnd.nextInt(5); k > 0; k--) alphabet[rnd.nextInt(alphabet.length)]].join(),
      ];
      final expected = await Stream.fromIterable(chunks).transform(const LineSplitter()).toList();
      expect(await split(chunks), expected, reason: '$chunks');
    }
  });

  test('B-SESSION-16 a line over the limit keeps its start, the next one is intact', () async {
    final lines = await split(['first\r\n', 'x' * 7, 'y' * 7, 'z\nnext\nlast'], max: 10);
    expect(lines, ['first', 'xxxxxxxyyy', 'next', 'last']);
    // exactly at the limit nothing is lost
    expect(await split(['x' * 10, '\n'], max: 10), ['x' * 10]);
  });
}
