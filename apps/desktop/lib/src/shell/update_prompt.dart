// Update of the app in the title bar: the chip and the dialog it opens.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../dialogs/update_dialog.dart';
import '../l10n/l10n.dart';
import '../platform/platform.dart';
import '../state/app_state.dart';

/// «Restart for …» when an update is ready; the dialog never opens during a
/// session.
class UpdateChip extends StatelessWidget {
  const UpdateChip({required this.platform});
  final PlatformServices platform;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: platform.updates,
    builder: (context, _) {
      final v = platform.updates.ready;
      if (v == null) return const SizedBox.shrink();
      return MsChip(
        context.s.shell.restartFor(v),
        tone: MsChipTone.update,
        icon: const MsIcon(MsIcons.download),
        onTap: () async {
          if (await showUpdateReady(context, version: v)) await platform.updates.restart();
        },
      );
    },
  );
}

/// The centered dialog for a ready update: at startup (if the version was
/// not postponed) and after «Check now» in the settings. «Later»
/// leaves only the notification at the top and holds until an even newer
/// version comes out. Never during a session.
class UpdatePrompt extends StatefulWidget {
  const UpdatePrompt({required this.app, required this.platform});
  final AppState app;
  final PlatformServices platform;

  @override
  State<UpdatePrompt> createState() => _UpdatePromptState();
}

class _UpdatePromptState extends State<UpdatePrompt> {
  int _seen = 0;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_check);
    // the startup request can arrive before the shell exists
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    widget.app.removeListener(_check);
    super.dispose();
  }

  Future<void> _check() async {
    final app = widget.app;
    if (!mounted || _open || app.updatePromptSeq == _seen) return;
    _seen = app.updatePromptSeq;
    final explicit = app.updatePromptExplicit;
    final up = widget.platform.updates;
    // also a version still downloading: the dialog is the first thing seen
    // and becomes «Restart now» when it is ready
    final v = up.ready ?? up.downloading;
    if (v == null || app.hosting || !app.shouldPromptUpdate(v, explicit: explicit)) return;
    _open = true;
    try {
      if (await showUpdateReady(context, version: v, updates: up)) {
        await widget.platform.updates.restart();
      } else {
        // the preference applies at once; the file is written later, without
        // keeping the dialog closed for the next «Check now»
        unawaited(app.setPref('updateLater', v));
      }
    } finally {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
