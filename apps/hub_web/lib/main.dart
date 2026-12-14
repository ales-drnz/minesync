// Web UI startup for the hub: URLs without `#`, browser transport and services,
// state and app. Web only (imports package:web): tests mount HubWebApp with a
// fake HubApi.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'src/api/browser_transport.dart';
import 'src/api/http_hub_api.dart';
import 'src/app.dart';
import 'src/platform/browser_platform.dart';
import 'src/state/hub_state.dart';

void main() {
  usePathUrlStrategy();
  final platform = BrowserPlatform();
  final state = HubState(
    HubDeps(api: HttpHubApi(BrowserTransport(), platform.origin), platform: platform),
  );
  runApp(HubWebApp(state: state));
  unawaited(state.start());
}
