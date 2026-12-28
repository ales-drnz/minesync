// Frame of every page: header, content and, on a phone, the places at the
// bottom. If the hub answers 401, «Device not recognised» takes the page's place.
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
    final denied = HubStateScope.of(context).connection == HubConnection.denied;
    return ColoredBox(
      color: MsTheme.colorsOf(context).surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HubHeader(location: location),
          Expanded(child: denied ? const AccessDeniedPage() : child),
          if (!denied && MsTheme.phoneOf(context)) HubNavBar(location: location),
        ],
      ),
    );
  }
}
