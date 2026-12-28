// Sends an edit of the server settings to the hub.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../api/hub_api.dart';
import '../../../widgets/feedback.dart';
import '../../../state/hub_state.dart';
import '../server_data.dart';

Future<void> patchServer(BuildContext context, String id, SpacePatch p, String done) async {
  final app = HubStateScope.read(context);
  final data = ServerData.of(app, id);
  try {
    final d = await app.api.updateSpace(id, p);
    data.setDetails(d);
    if (context.mounted) toast(context, done);
    await app.refreshSpaces();
  } on Object catch (e) {
    if (context.mounted) toastError(context, e);
    rethrow;
  }
}
