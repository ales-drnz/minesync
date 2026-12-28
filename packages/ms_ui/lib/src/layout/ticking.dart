// Text that says how long ago: rebuilt from time to time, alone.
import 'dart:async';

import 'package:flutter/widgets.dart';

/// Rebuilds [builder] every [every], and nothing else around it.
class Ticking extends StatefulWidget {
  const Ticking({super.key, required this.builder, this.every = const Duration(seconds: 30)});

  final WidgetBuilder builder;
  final Duration every;

  @override
  State<Ticking> createState() => _TickingState();
}

class _TickingState extends State<Ticking> {
  Timer? _timer;

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(widget.every, (_) => setState(() {}));
  }

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(Ticking old) {
    super.didUpdateWidget(old);
    if (old.every != widget.every) _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
