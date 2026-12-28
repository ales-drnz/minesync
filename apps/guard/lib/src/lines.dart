// Splitting the server console into lines with bounded memory. A mod that
// prints a whole NBT, or a program that never writes a newline, must not
// make the guard grow: the reading goes on, only the excess is dropped.
import 'dart:async';

/// Longest line the guard passes on, in UTF-16 units. One more than what the
/// app shows (`maxConsoleLine` in ms_minecraft), so the app still sees that
/// the line was longer and marks it as truncated.
const int maxLineLength = 64 * 1024 + 1;

/// Splits into lines like `LineSplitter` (`\n`, `\r\n` and `\r` alone), but
/// keeps only the first [max] units of each one: the rest is read and
/// dropped, and the next line arrives intact (B-SESSION-16).
final class BoundedLineSplitter extends StreamTransformerBase<String, String> {
  const BoundedLineSplitter({this.max = maxLineLength});

  final int max;

  @override
  Stream<String> bind(Stream<String> stream) =>
      Stream.eventTransformed(stream, (out) => _LineSink(out, max));
}

final class _LineSink implements EventSink<String> {
  _LineSink(this._out, this._max);

  final EventSink<String> _out;
  final int _max;
  final _line = StringBuffer();

  /// The last unit was `\r`: a `\n` right after it belongs to the same end
  /// of line, even in the next chunk.
  bool _afterCr = false;

  @override
  void add(String chunk) {
    var start = 0;
    for (var i = 0; i < chunk.length; i++) {
      final c = chunk.codeUnitAt(i);
      final lfOfCr = _afterCr && c == 0x0A;
      _afterCr = c == 0x0D;
      if (lfOfCr) {
        start = i + 1;
      } else if (c == 0x0A || c == 0x0D) {
        _keep(chunk, start, i);
        _emit();
        start = i + 1;
      }
    }
    _keep(chunk, start, chunk.length);
  }

  void _keep(String chunk, int start, int end) {
    final room = _max - _line.length;
    if (end - start > room) end = start + room;
    if (end > start) _line.write(chunk.substring(start, end));
  }

  void _emit() {
    _out.add(_line.toString());
    _line.clear();
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) => _out.addError(error, stackTrace);

  @override
  void close() {
    // last line without an end
    if (_line.isNotEmpty) _emit();
    _out.close();
  }
}
