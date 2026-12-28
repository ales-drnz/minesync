// Dialogs of the changes bar: apply while someone is playing and the «Apply
// and upload» confirmation.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../dialogs/dialog_text.dart';
import '../../l10n/l10n.dart';
import 'mod_labels.dart';

/// Refusal with the option to apply when the server frees up. True if
/// the user queues the changes.
Future<bool> showLockedApplyDialog(
  BuildContext context, {
  required String holder,
  required String server,
  required int changes,
  required int next,
  required String since,
  required int online,
  bool saving = false,
}) async =>
    await showMsDialog<bool>(
      context: context,
      builder: (_) => LockedApplyDialog(
        holder: holder,
        server: server,
        changes: changes,
        next: next,
        since: since,
        online: online,
        saving: saving,
      ),
    ) ??
    false;

class LockedApplyDialog extends StatefulWidget {
  const LockedApplyDialog({
    super.key,
    required this.holder,
    required this.server,
    required this.changes,
    required this.next,
    required this.since,
    required this.online,
    this.saving = false,
  });

  final String holder;
  final String server;
  final int changes;
  final int next;
  final String since;
  final int online;

  /// The holder is only uploading from the app.
  final bool saving;

  @override
  State<LockedApplyDialog> createState() => _LockedApplyDialogState();
}

class _LockedApplyDialogState extends State<LockedApplyDialog> {
  var _queue = true;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    return MsDialog(
      title: s.lockedTitle2(widget.holder, widget.server, saving: widget.saving),
      icon: const MsIcon(MsIcons.lock),
      tone: MsDialogTone.warn,
      onDismiss: () => Navigator.of(context).pop(false),
      body: MsStack(
        gap: 12,
        children: [
          dialogText(s.lockedText2(saving: widget.saving)),
          MsFacts([
            MsFact(s.yourChanges, s.yourChangesValue(widget.changes)),
            MsFact(
              widget.saving ? context.s.lock.saving : s.inGame,
              s.inGameValue(widget.holder, widget.since, widget.online),
            ),
            MsFact(s.whenFree(saving: widget.saving), s.whenFreeValue(widget.next)),
          ]),
          MsSwitch(
            value: _queue,
            label: s.queueSwitch,
            description: s.queueSwitchHint,
            onChanged: (v) => setState(() => _queue = v),
          ),
        ],
      ),
      actions: [
        MsButton(label: context.s.actions.close, onPressed: () => Navigator.of(context).pop(false)),
        MsButton(
          label: s.wait,
          variant: MsButtonVariant.primary,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(_queue),
        ),
      ],
    );
  }
}

Future<bool> showApplyConfirmDialog(
  BuildContext context, {
  required PackDiff diff,
  required String server,
  required int next,
  required int head,
  bool packIsNew = false,
}) async =>
    await showMsDialog<bool>(
      context: context,
      builder: (_) => ApplyConfirmDialog(
        diff: diff,
        server: server,
        next: next,
        head: head,
        packIsNew: packIsNew,
      ),
    ) ??
    false;

class ApplyConfirmDialog extends StatelessWidget {
  const ApplyConfirmDialog({
    super.key,
    required this.diff,
    required this.server,
    required this.next,
    required this.head,
    this.packIsNew = false,
  });

  final PackDiff diff;
  final String server;
  final int next;
  final int head;
  final bool packIsNew;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    final fmt = context.s.fmt;
    final downloads = [...diff.added, for (final (_, b) in diff.updated) b];
    final bytes = downloads.fold(0, (a, m) => a + m.size);
    final lines = changeLines(context, diff, packIsNew: packIsNew);
    return MsDialog(
      title: s.confirmTitle,
      icon: const MsIcon(MsIcons.upload),
      onDismiss: () => Navigator.of(context).pop(false),
      body: MsStack(
        gap: 12,
        children: [
          dialogText(s.confirmText(next, server)),
          MsList(
            children: [
              for (final l in lines.take(8)) MsListRow(title: l),
              if (lines.length > 8) MsListRow(title: s.andMore(lines.length - 8)),
            ],
          ),
          MsFacts([
            MsFact(
              s.size,
              downloads.isEmpty
                  ? s.noDownload
                  : s.confirmDownload(downloads.length, fmt.size(bytes)),
            ),
            MsFact(s.backTerm, s.historyBack(head)),
            MsFact(s.forPlayers, s.forPlayersValue),
          ]),
        ],
      ),
      actions: [
        MsButton(
          label: context.s.actions.cancel,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        MsButton(
          label: s.confirmApply,
          variant: MsButtonVariant.primary,
          icon: const MsIcon(MsIcons.upload),
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}
