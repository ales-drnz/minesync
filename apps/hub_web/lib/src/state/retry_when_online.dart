// What could not be read while the hub was out of reach is read again when it
// answers.
import 'dart:async';

import 'package:flutter/widgets.dart';

import 'hub_state.dart';

mixin RetryWhenOnline<T extends StatefulWidget> on State<T> {
  int? _connections;

  /// Something is in error, to ask again.
  bool failed = false;

  /// Asks again; called before a build.
  void retryFailed();

  /// [f], remembering whether it fails.
  Future<R> watched<R>(Future<R> f) {
    unawaited(f.then<void>((_) {}, onError: (Object _) => failed = true));
    return f;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final now = HubStateScope.of(context).connections;
    final again = _connections != null && now != _connections && failed;
    _connections = now;
    if (!again) return;
    failed = false;
    retryFailed();
  }
}
