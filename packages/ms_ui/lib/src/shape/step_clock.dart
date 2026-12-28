// Animations that change a few times per second: a timer, not a frame for
// every refresh of the screen.
import 'dart:async';

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// Rebuilds [builder] with a number that goes from 0 to [steps] - 1 and starts
/// again, one step every [every]. With reduced motion it stays at [still] and
/// nothing is scheduled; the same happens where tickers are off (a route
/// covered by another).
class MsStepClock extends StatefulWidget {
  const MsStepClock({
    super.key,
    required this.steps,
    required this.every,
    required this.builder,
    this.still = 0,
    this.running = true,
  });

  final int steps;
  final Duration every;

  /// Step shown while it does not run.
  final int still;
  final bool running;
  final Widget Function(BuildContext context, int step) builder;

  @override
  State<MsStepClock> createState() => _MsStepClockState();
}

class _MsStepClockState extends State<MsStepClock> {
  Timer? _timer;
  int _step = 0;

  void _sync() {
    final run =
        widget.running && !MsTheme.reducedMotionOf(context) && TickerMode.valuesOf(context).enabled;
    if (run) {
      _timer ??= Timer.periodic(
        widget.every,
        (_) => setState(() => _step = (_step + 1) % widget.steps),
      );
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(MsStepClock old) {
    super.didUpdateWidget(old);
    if (old.every != widget.every) {
      _timer?.cancel();
      _timer = null;
    }
    _sync();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _timer == null ? widget.still : _step);
}
