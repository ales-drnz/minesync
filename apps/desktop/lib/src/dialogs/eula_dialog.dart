// The Minecraft EULA.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';

/// Address of the Minecraft EULA.
const minecraftEulaUrl = 'https://aka.ms/MinecraftEULA';

class EulaDialog extends StatelessWidget {
  const EulaDialog({super.key, required this.server, required this.onRead, required this.onAnswer});

  final String server;

  /// Opens [minecraftEulaUrl].
  final VoidCallback onRead;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final t = context.s.sessionDialogs;
    return MsDialog(
      title: t.eulaTitle,
      icon: MsIcons.shield,
      onDismiss: () => onAnswer(false),
      body: MsStack(
        children: [
          MsText(t.eulaText(server)),
          MsWrap(
            children: [
              MsButton(
                label: t.eulaRead,
                icon: MsIcons.globe,
                size: MsButtonSize.medium,
                onPressed: onRead,
              ),
            ],
          ),
          MsText(t.eulaHint, tone: MsTextTone.secondary, role: MsTextRole.bodyS),
        ],
      ),
      actions: [
        MsButton(label: context.s.actions.cancel, onPressed: () => onAnswer(false)),
        MsButton(
          label: t.eulaAccept,
          variant: MsButtonVariant.primary,
          onPressed: () => onAnswer(true),
        ),
      ],
    );
  }
}

/// Asks to accept the EULA; true if accepted (the app writes eula=true).
Future<bool> showEulaDialog(BuildContext context, {required String server}) async {
  final tools = AppStateScope.read(context).modpackEnv.tools;
  final r = await showMsDialog<bool>(
    context: context,
    builder: (ctx) => EulaDialog(
      server: server,
      onRead: () => unawaited(tools.openUrl(minecraftEulaUrl)),
      onAnswer: (v) => Navigator.of(ctx).pop(v),
    ),
  );
  return r ?? false;
}
