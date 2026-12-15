// Frame of every page: solid background as in the app, header and content. If
// the hub answers 401, «Device not recognised» takes the page's place.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../state/hub_state.dart';
import 'access_denied.dart';
import 'header.dart';

class HubShell extends StatelessWidget {
  const HubShell({super.key, required this.location, required this.child});

  /// Current path (for the highlighted tab).
  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final c = MsTheme.colorsOf(context);
    // same background as the app: the theme color, without texture
    return ColoredBox(
      color: c.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HubHeader(location: location),
          Expanded(
            child: app.connection == HubConnection.denied ? const AccessDeniedPage() : child,
          ),
        ],
      ),
    );
  }
}
