// Confirmations of the history: delete a version, restore an intact file.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show RestoreDialog;

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';

class DeleteDialog extends StatefulWidget {
  const DeleteDialog({super.key, required this.space, required this.gen});

  final SpaceSummary space;
  final GenerationSummary gen;

  @override
  State<DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<DeleteDialog> {
  late final Future<int> _freed;

  @override
  void initState() {
    super.initState();
    _freed = HubStateScope.read(context).api.freed(widget.space.id, widget.gen.n);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final h = s.server.history;
    final f = s.fmt;
    final g = widget.gen;
    final n = f.gen(g.n);
    return MsDialog(
      title: h.deleteTitle(n),
      icon: MsIcons.trash,
      tone: MsDialogTone.danger,
      step: h.irreversible,
      onDismiss: () => Navigator.of(context).pop(false),
      body: FutureBuilder<int>(
        future: _freed,
        builder: (context, snap) => MsText.rich([
          MsSpan(h.deleteBody1),
          MsSpan('$n (${s.versions.title(g)})', strong: true),
          MsSpan(h.deleteBody2(g.author)),
          MsSpan(snap.hasData ? f.size(snap.data!) : (snap.hasError ? '?' : '…'), strong: true),
          const MsSpan('.'),
        ]),
      ),
      actions: [
        MsButton(label: s.actions.cancel, onPressed: () => Navigator.of(context).pop(false)),
        MsButton(
          label: h.deleteConfirm(n),
          variant: MsButtonVariant.danger,
          icon: MsIcons.trash,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

class RestoreFileDialog extends StatelessWidget {
  const RestoreFileDialog({super.key, required this.space, required this.report});

  final SpaceSummary space;
  final DamagedReport report;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final h = s.server.history;
    final f = s.fmt;
    final from = f.gen(report.lastIntact!);
    final blocker = RestoreDialog.blockerOf(space);
    return MsDialog(
      title: h.restoreFileTitle,
      icon: MsIcons.warn,
      onDismiss: () => Navigator.of(context).pop(false),
      body: MsStack(
        gap: 16,
        children: [
          MsText(report.file.path, role: MsTextRole.mono),
          MsText(h.restoreFileBody(from, f.gen(space.headN), f.gen(space.headN + 1))),
          if (blocker != null)
            MsAlert(
              tone: MsTone.stale,
              title: s.versions.restoreBlockedTitle,
              text: s.versions.restoreBlocked(
                blocker.name,
                space.name,
                uploading: blocker.info.action == 'push',
              ),
            ),
        ],
      ),
      actions: [
        MsButton(label: s.actions.cancel, onPressed: () => Navigator.of(context).pop(false)),
        MsButton(
          label: h.restoreFileConfirm,
          variant: MsButtonVariant.primary,
          onPressed: blocker != null ? null : () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}
