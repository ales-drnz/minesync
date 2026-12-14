// Feedback common to all pages: popup notifications, copy to clipboard, error
// text, confirmation by typing the name.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../api/hub_api.dart';
import '../l10n/l10n.dart';
import '../state/hub_state.dart';

/// Access to the popup notifications controller.
class ToastScope extends InheritedWidget {
  const ToastScope({super.key, required this.controller, required super.child});
  final MsToastController controller;

  static MsToastController of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ToastScope>()!.controller;

  @override
  bool updateShouldNotify(ToastScope old) => old.controller != controller;
}

/// Shows a popup notification.
void toast(BuildContext context, String title, {String? text, MsToastTone tone = MsToastTone.ok}) =>
    ToastScope.of(context).show(MsToastData(title: title, text: text, tone: tone));

/// Error notification for [e] (ApiError, hub offline or other).
void toastError(BuildContext context, Object e) =>
    toast(context, errorText(context.s, e), tone: MsToastTone.err);

/// Copies [text] to the clipboard and says so with a notification.
Future<void> copyText(BuildContext context, String text) async {
  final s = context.s;
  final toasts = ToastScope.of(context);
  await HubStateScope.read(context).platform.copy(text);
  toasts.show(MsToastData(title: s.shell.copied, tone: MsToastTone.ok));
}

/// User text for an error.
String errorText(WebStrings s, Object e) => switch (e) {
  ApiError() => s.common.apiError(e.code, e.details),
  HubOffline() => s.common.offlineError,
  _ => s.common.unexpected('$e'),
};

/// Confirms an irreversible action by making the user type [name] (e.g.
/// deleting a server). true if confirmed.
Future<bool> confirmByName(
  BuildContext context, {
  required String title,
  required Widget body,
  required String name,
  required String confirmLabel,
  String? help,
}) {
  final s = context.s.common;
  return showMsTypeToConfirm(
    context: context,
    title: title,
    body: body,
    expected: name,
    promptBefore: s.typeBefore,
    promptAfter: s.typeAfter,
    cancelLabel: s.cancel,
    confirmLabel: confirmLabel,
    help: help,
  );
}
