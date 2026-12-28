// Settings of a server on this PC.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../screens/errors.dart';
import '../state/space_state.dart';

/// The server's folder on this PC.
Future<void> showServerSettingsDialog(BuildContext context, SpaceState ss) {
  return showMsDialog<void>(
    context: context,
    builder: (_) => ServerSettingsDialog(state: ss),
  );
}

class ServerSettingsDialog extends StatefulWidget {
  const ServerSettingsDialog({super.key, required this.state});

  final SpaceState state;

  @override
  State<ServerSettingsDialog> createState() => _ServerSettingsDialogState();
}

class _ServerSettingsDialogState extends State<ServerSettingsDialog> {
  late final _folder = TextEditingController(
    text: widget.state.folder ?? widget.state.suggestedFolder,
  );
  String? _error;

  @override
  void dispose() {
    _folder.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final path = _folder.text.trim();
    if (path.isEmpty) return;
    try {
      await widget.state.linkTo(path);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorText(context.s, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s.server;
    return MsDialog(
      title: s.folderLabel,
      icon: MsIcons.folder,
      onDismiss: () => Navigator.of(context).pop(),
      body: MsStack(
        children: [
          MsText(s.folderHint),
          MsTextInput(
            semanticLabel: s.folderLabel,
            icon: MsIcons.folder,
            error: _error,
            controller: _folder,
            mono: true,
            autofocus: true,
            onSubmitted: (_) => _save(),
          ),
        ],
      ),
      actions: [
        MsButton(label: context.s.actions.cancel, onPressed: () => Navigator.of(context).pop()),
        MsButton(label: context.s.actions.save, variant: MsButtonVariant.primary, onPressed: _save),
      ],
    );
  }
}
