// Hub clock: wall time for timestamps and a monotonic clock for deadlines
// (lock, push). Tests use the FakeClock of testing/ to travel in time.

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
