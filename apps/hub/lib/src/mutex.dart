// Event loop concurrency primitives: async mutex and FIFO semaphore.
import 'dart:async';

/// Async mutex: critical sections run one at a time, in order of arrival.
/// Not reentrant.
final class Mutex {
  Future<void> _tail = Future.value();

  Future<T> run<T>(FutureOr<T> Function() body) {
    final prev = _tail;
    final done = Completer<void>();
    _tail = done.future;
    return prev.then((_) async {
      try {
        return await body();
      } finally {
        done.complete();
      }
    });
  }
}

/// Counting semaphore with a FIFO queue.
final class Semaphore {
  Semaphore(this.permits);
  final int permits;
  int _used = 0;
  final _queue = <Completer<void>>[];

  int get active => _used;
  int get queued => _queue.length;

  Future<void> acquire() {
    if (_used < permits) {
      _used++;
      return Future.value();
    }
    final c = Completer<void>();
    _queue.add(c);
    return c.future;
  }

  void release() {
    if (_queue.isNotEmpty) {
      // the slot goes to the first in the queue: the counter stays the same
      _queue.removeAt(0).complete();
    } else {
      _used--;
    }
  }
}
