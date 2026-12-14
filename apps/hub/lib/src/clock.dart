// Hub clock: wall time for timestamps and a monotonic clock for deadlines
// (lock, push). Tests use [FakeClock] to travel in time.

/// Time source.
abstract interface class Clock {
  /// Wall time in milliseconds since the epoch (UTC).
  int wallMs();

  /// Monotonic milliseconds: they never go back, even if the system time
  /// changes. Only useful as differences.
  int monoMs();

  /// Wall time as a local [DateTime] (for calendar days).
  DateTime now();
}

/// Real clock.
final class SystemClock implements Clock {
  SystemClock() : _sw = Stopwatch()..start();
  final Stopwatch _sw;

  @override
  int wallMs() => DateTime.now().millisecondsSinceEpoch;

  @override
  int monoMs() => _sw.elapsedMilliseconds;

  @override
  DateTime now() => DateTime.now();
}

/// Manual clock for tests: starts at [start] and only advances with
/// [advance]. [setWall] moves only the wall time (clock changed).
final class FakeClock implements Clock {
  FakeClock([DateTime? start]) : _wall = (start ?? DateTime.now()).millisecondsSinceEpoch;
  int _wall;
  int _mono = 0;

  void advance(Duration d) {
    _wall += d.inMilliseconds;
    _mono += d.inMilliseconds;
  }

  void setWall(DateTime t) => _wall = t.millisecondsSinceEpoch;

  @override
  int wallMs() => _wall;

  @override
  int monoMs() => _mono;

  @override
  DateTime now() => DateTime.fromMillisecondsSinceEpoch(_wall);
}
