// Feedback common to all pages: error notices and copies, in the words of the
// hub.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../api/hub_api.dart';
import '../l10n/l10n.dart';
import '../state/hub_state.dart';

/// Notice for [e] (ApiError, hub offline or other); it stays until closed.
void toastError(BuildContext context, Object e) =>
    toast(context, errorText(context.s, e), error: true);

/// Copies [value] and says so. It goes through the platform because the hub is
/// often opened without HTTPS.
Future<void> copyToClipboard(BuildContext context, String value) {
  final platform = HubStateScope.read(context).platform;
  return copyText(
    context,
    value,
    done: context.s.actions.copied,
    write: (v) async {
      await platform.copy(v);
      return true;
    },
  );
}

/// User text for an error.
String errorText(WebStrings s, Object e) => switch (e) {
  ApiError() => s.errors.api(e.code, e.details),
  HubOffline() => s.errors.offline,
  _ => s.errors.unexpected('$e'),
};
