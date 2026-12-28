// Dialogs of the changes bar: apply while someone is playing and the «Apply
// and upload» confirmation.
import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import 'mod_labels.dart';

/// Refusal with the option to apply when the server frees up. True if
/// the user queues the changes.
Future<bool> showLockedApplyDialog(
  BuildContext context, {
  required String? holder,
  required String server,
  required int changes,
  required int next,
  required String since,
  required int online,
  bool uploading = false,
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
        uploading: uploading,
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
    this.uploading = false,
  });

  /// Who holds the server; null for the reader.
  final String? holder;
  final String server;
  final int changes;
  final int next;
  final String since;
  final int online;

  /// The holder is only uploading from the app.
  final bool uploading;

  @override
  State<LockedApplyDialog> createState() => _LockedApplyDialogState();
}

class _LockedApplyDialogState extends State<LockedApplyDialog> {
  var _queue = true;

  @override
  Widget build(BuildContext context) {
    final s = context.s.modpack;
    return MsDialog(
      title: s.lockedTitle2(widget.holder, widget.server, uploading: widget.uploading),
      icon: MsIcons.lock,
      tone: MsDialogTone.warn,
      onDismiss: () => Navigator.of(context).pop(false),
      body: MsStack(
        gap: 12,
        children: [
          MsText(s.lockedText2(uploading: widget.uploading)),
          MsFacts([
            MsFact(s.yourChanges, s.yourChangesValue(widget.changes)),
            MsFact(
              widget.uploading ? context.s.lock.uploading : s.inGame,
              s.inGameValue(widget.holder, widget.since, widget.online),
            ),
            MsFact(
              s.whenFree(uploading: widget.uploading, mine: widget.holder == null),
              s.whenFreeValue(widget.next),
            ),
          ]),
          MsCheckbox(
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
      icon: MsIcons.upload,
      onDismiss: () => Navigator.of(context).pop(false),
      body: MsStack(
        gap: 12,
        children: [
          MsText(s.confirmText(next, server)),
          MsList(
            children: [
              for (final l in lines.take(8)) MsListRow(title: l),
              if (lines.length > 8) MsListRow(title: s.andMore(lines.length - 8)),
            ],
          ),
          MsFacts([
            MsFact(
              s.download,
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
          icon: MsIcons.upload,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}
