// A new version of the app.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../platform/platform.dart' show UpdateService;
import '../state/app_state.dart';
import 'dialog_text.dart';

class UpdateReadyDialog extends StatelessWidget {
  const UpdateReadyDialog({
    super.key,
    required this.version,
    required this.notes,
    required this.onRestart,
    required this.onLater,
    this.stage = UpdateStage.ready,
    this.progress,
  });

  final String version;
  final List<String> notes;
  final VoidCallback onRestart;
  final VoidCallback onLater;

  /// Ready, still downloading (with [progress]) or download failed.
  final UpdateStage stage;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final t = context.s.dialogs;
    final ready = stage == UpdateStage.ready;
    return MsDialog(
      title: ready ? t.updateTitle(version) : t.updateFoundTitle(version),
      icon: const MsIcon(MsIcons.download),
      onDismiss: onLater,
      body: MsStack(
        gap: 12,
        children: [
          switch (stage) {
            UpdateStage.ready => dialogText(t.updateText),
            UpdateStage.downloading => dialogText(t.updateDownloading),
            UpdateStage.failed => dialogText(t.updateFailed, tone: MsTextTone.secondary),
          },
          if (stage == UpdateStage.downloading)
            progress == null
                ? MsProgress.indeterminate(semanticLabel: t.updateDownloading)
                : MsProgress(
                    value: progress!,
                    semanticLabel: t.updateDownloading,
                    valueLabel: '${(progress! * 100).round()}%',
                  ),
          if (notes.isNotEmpty)
            Semantics(
              label: t.updateNotes,
              container: true,
              child: MsStack(gap: 8, children: [for (final n in notes) MsText(n)]),
            ),
          dialogText(t.updateHint(version), tone: MsTextTone.secondary, small: true),
        ],
      ),
      actions: [
        MsButton(label: t.notNow, onPressed: onLater),
        if (stage != UpdateStage.failed)
          MsButton(
            label: t.restartNow,
            variant: MsButtonVariant.primary,
            autofocus: ready,
            onPressed: ready ? onRestart : null,
          ),
      ],
    );
  }
}

/// Update stage shown by [UpdateReadyDialog].
enum UpdateStage { downloading, ready, failed }

/// «Restart now» / «Not now». Never during a session: with a server running it
/// returns false without showing anything (the chip in the bar remains).
/// With [updates] the dialog follows the download: it opens as soon as the new
/// version is found and the restart is enabled when it is ready.
Future<bool> showUpdateReady(
  BuildContext context, {
  required String version,
  List<String> notes = const [],
  UpdateService? updates,
}) async {
  if (AppStateScope.read(context).hosting) return false;
  Widget dialog(BuildContext ctx, UpdateStage stage, String v, double? progress) =>
      UpdateReadyDialog(
        version: v,
        notes: notes,
        stage: stage,
        progress: progress,
        onRestart: () => Navigator.of(ctx).pop(true),
        onLater: () => Navigator.of(ctx).pop(false),
      );
  final r = await showMsDialog<bool>(
    context: context,
    builder: (ctx) => updates == null
        ? dialog(ctx, UpdateStage.ready, version, null)
        : ListenableBuilder(
            listenable: updates,
            builder: (ctx, _) {
              final ready = updates.ready;
              if (ready != null) return dialog(ctx, UpdateStage.ready, ready, null);
              final d = updates.downloading;
              if (d != null) return dialog(ctx, UpdateStage.downloading, d, updates.progress);
              return dialog(ctx, UpdateStage.failed, version, null);
            },
          ),
  );
  return r ?? false;
}
