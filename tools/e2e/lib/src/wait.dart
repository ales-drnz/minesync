// Waiting for something the app or the launcher does, and reading their
// logs from a mark: every check looks only at the lines written after the
// action it tests.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Polls [probe] until it returns something other than null or false.
Future<T> waitFor<T extends Object>(
  String what,
  FutureOr<T?> Function() probe, {
  Duration timeout = const Duration(seconds: 60),
  Duration every = const Duration(milliseconds: 250),
}) async {
  final end = DateTime.now().add(timeout);
  while (true) {
    final v = await probe();
    if (v != null && v != false) return v;
    if (DateTime.now().isAfter(end)) {
      throw TimeoutException('waiting ${timeout.inSeconds} s for $what', timeout);
    }
    await Future<void>.delayed(every);
  }
}

/// A log file read from a mark.
final class LogFile {
  LogFile(this.path);

  final String path;
  int _mark = 0;

  int get _length {
    try {
      return File(path).lengthSync();
    } on FileSystemException {
      return 0;
    }
  }

  /// Later reads start here. A file that was rotated meanwhile (shorter
  /// than the mark) is read again from its start.
  void mark() => _mark = _length;

  /// Text written since the mark.
  String get sinceMark {
    final f = File(path);
    if (!f.existsSync()) return '';
    final len = f.lengthSync();
    final from = len < _mark ? 0 : _mark;
    final raf = f.openSync();
    try {
      raf.setPositionSync(from);
      return utf8.decode(raf.readSync(len - from), allowMalformed: true);
    } finally {
      raf.closeSync();
    }
  }

  /// Waits for [pattern] in the text written since the mark.
  Future<String> waitFor(Pattern pattern, {Duration timeout = const Duration(seconds: 60)}) =>
      _waitLine(this, pattern, timeout);

  bool contains(Pattern pattern) => sinceMark.contains(pattern);
}

Future<String> _waitLine(LogFile log, Pattern pattern, Duration timeout) async {
  try {
    return await waitFor('"$pattern" in ${log.path}', () {
      final t = log.sinceMark;
      return t.contains(pattern) ? t : null;
    }, timeout: timeout);
  } on TimeoutException {
    throw TestFailureText(
      'no "$pattern" in ${log.path}; written since the mark:\n${log.sinceMark}',
    );
  }
}

/// A failure whose message carries the log that explains it.
final class TestFailureText implements Exception {
  TestFailureText(this.message);
  final String message;
  @override
  String toString() => message;
}
