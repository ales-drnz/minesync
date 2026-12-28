// The Minecraft EULA.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';

/// Address of the Minecraft EULA.
const minecraftEulaUrl = 'https://aka.ms/MinecraftEULA';

class EulaDialog extends StatelessWidget {
  const EulaDialog({super.key, required this.server, required this.onAnswer});

  final String server;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final t = context.s.sessionDialogs;
    return MsDialog(
      title: t.eulaTitle,
      icon: MsIcons.shield,
      onDismiss: () => onAnswer(false),
      body: MsStack(
        gap: 12,
        children: [
          MsText(t.eulaText(server)),
          MsWrap(
            children: [
              MsText(t.eulaRead),
              const MsText(minecraftEulaUrl, role: MsTextRole.mono),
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
          autofocus: true,
          onPressed: () => onAnswer(true),
        ),
      ],
    );
  }
}

/// Asks to accept the EULA; true if accepted (the app writes eula=true).
Future<bool> showEulaDialog(BuildContext context, {required String server}) async {
  final r = await showMsDialog<bool>(
    context: context,
    builder: (ctx) => EulaDialog(server: server, onAnswer: (v) => Navigator.of(ctx).pop(v)),
  );
  return r ?? false;
}
