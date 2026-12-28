// The hub is out of reach, above the content of a page.
import 'package:flutter/widgets.dart';
import 'package:ms_views/ms_views.dart' show OfflineNotice;

import '../state/app_state.dart';

/// The notice with what the app knows of the connection. For the pages to show
/// while it is [Connection.offline].
class HubOffline extends StatelessWidget {
  const HubOffline({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    return OfflineNotice(inApp: true, retryIn: app.deps.retryEvery.inSeconds, onRetry: app.retry);
  }
}
