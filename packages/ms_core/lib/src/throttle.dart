// Limite di banda degli upload: secchiello di gettoni con un piccolo burst
// iniziale, applicato allo stream dei byte.
import 'dart:async';

/// Secchiello di gettoni condiviso: tutti gli stream passati ad [apply]
/// insieme non superano [bytesPerSecond] (0 o meno = nessun limite). Serve
/// per gli upload in parallelo, che altrimenti avrebbero un limite ciascuno.
final class Throttle {
  Throttle(this.bytesPerSecond, {Duration burst = const Duration(milliseconds: 250)})
    : _burstBytes = bytesPerSecond * burst.inMicroseconds ~/ 1000000;

  final int bytesPerSecond;
  final int _burstBytes;
  final _sw = Stopwatch()..start();
  var _sent = 0;

  /// [s] limitato insieme agli altri stream di questo secchiello.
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

/// Restituisce [s] limitato a [bytesPerSecond] (0 o meno = nessun limite).
Stream<List<int>> throttle(
  Stream<List<int>> s,
  int bytesPerSecond, {
  Duration burst = const Duration(milliseconds: 250),
}) => Throttle(bytesPerSecond, burst: burst).apply(s);
