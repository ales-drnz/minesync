// Settings of a server on this PC.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';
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
      setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s.server;
    final app = AppStateScope.of(context);
    return MsDialog(
      title: s.settingsTitle(app.space(widget.state.id)?.name ?? widget.state.id),
      icon: const MsIcon(MsIcons.gear),
      onDismiss: () => Navigator.of(context).pop(),
      body: MsField(
        label: s.folderLabel,
        help: s.folderHint,
        error: _error,
        child: MsTextInput(
          controller: _folder,
          mono: true,
          autofocus: true,
          error: _error != null,
          onSubmitted: (_) => _save(),
        ),
      ),
      actions: [
        MsButton(label: context.s.actions.cancel, onPressed: () => Navigator.of(context).pop()),
        MsButton(label: context.s.actions.save, variant: MsButtonVariant.primary, onPressed: _save),
      ],
    );
  }
}
