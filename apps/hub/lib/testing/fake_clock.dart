// For tests only: a clock the test moves by hand.
import '../src/clock.dart';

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
