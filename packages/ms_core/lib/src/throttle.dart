// Upload bandwidth limit: token bucket with a small initial burst, applied
// to the byte stream.
import 'dart:async';

/// Shared token bucket: all the streams passed to [apply] together stay
/// within [bytesPerSecond] (0 or less = no limit). Needed for parallel
/// uploads, which would otherwise each have their own limit.
final class Throttle {
  Throttle(this.bytesPerSecond, {Duration burst = const Duration(milliseconds: 250)})
    : _burstBytes = bytesPerSecond * burst.inMicroseconds ~/ 1000000;

  final int bytesPerSecond;
  final int _burstBytes;
  final _sw = Stopwatch()..start();
  var _sent = 0;

  /// [s] limited together with the other streams of this bucket.
  Stream<List<int>> apply(Stream<List<int>> s) {
    if (bytesPerSecond <= 0) return s;
    return s.asyncMap((chunk) async {
      _sent += chunk.length;
      final due = Duration(microseconds: (_sent - _burstBytes) * 1000000 ~/ bytesPerSecond);
      final wait = due - _sw.elapsed;
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      return chunk;
    });
  }
}

/// Returns [s] limited to [bytesPerSecond] (0 or less = no limit).
Stream<List<int>> throttle(
  Stream<List<int>> s,
  int bytesPerSecond, {
  Duration burst = const Duration(milliseconds: 250),
}) => Throttle(bytesPerSecond, burst: burst).apply(s);
