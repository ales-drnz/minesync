// The springs of the motion scheme, one driver for all of them.
import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import '../theme.dart';
import '../tokens.g.dart';

/// The physics of one entry of [MsSprings].
SpringDescription msSpring((double, double) spring) =>
    SpringDescription.withDampingRatio(mass: 1, ratio: spring.$1, stiffness: spring.$2);

/// Drives one number from 0 to 1 with a spring; it schedules frames only while
/// the spring moves and it is still at once with reduced motion.
class MsSpringDriver {
  MsSpringDriver(this._vsync, this._onTick);

  final TickerProvider _vsync;
  final VoidCallback _onTick;
  AnimationController? _controller;

  /// 1 at rest; a spring that bounces goes beyond it for a moment.
  double get value => _controller?.value ?? 1;

  bool get isMoving => _controller?.isAnimating ?? false;

  /// Starts again from 0; with [animate] false it goes straight to 1.
  void start((double, double) spring, {required bool animate}) {
    if (!animate) {
      _controller?.value = 1;
      return;
    }
    final c = _controller ??= AnimationController.unbounded(vsync: _vsync, value: 1)
      ..addListener(_onTick);
    c.value = 0;
    c.animateWith(SpringSimulation(msSpring(spring), 0, 1, 0, snapToEnd: true));
  }

  void dispose() => _controller?.dispose();
}

/// Rebuilds [builder] with a number that follows [value] on a spring.
///
/// Round what comes out of it before painting (`PixelGrid.snap`), so that
/// every frame lies on the grid.
class MsSprung extends StatefulWidget {
  const MsSprung({
    super.key,
    required this.value,
    required this.builder,
    this.spring = MsSprings.fastSpatial,
    this.from,
  });

  final double value;

  /// Where the first frame starts; without it the widget appears at [value].
  final double? from;
  final (double, double) spring;
  final Widget Function(BuildContext context, double value) builder;

  @override
  State<MsSprung> createState() => _MsSprungState();
}

class _MsSprungState extends State<MsSprung> with SingleTickerProviderStateMixin {
  late final _driver = MsSpringDriver(this, () => setState(() {}));
  late double _from = widget.from ?? widget.value;
  bool _entered = false;

  double get _now => _from + (widget.value - _from) * _driver.value;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_entered) {
      _entered = true;
      if (_from != widget.value) _start();
    } else if (_driver.isMoving && MsTheme.reducedMotionOf(context)) {
      _start();
    }
  }

  @override
  void didUpdateWidget(MsSprung old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _from = _from + (old.value - _from) * _driver.value;
      _start();
    }
  }

  void _start() => _driver.start(widget.spring, animate: !MsTheme.reducedMotionOf(context));

  @override
  void dispose() {
    _driver.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _now);
}
