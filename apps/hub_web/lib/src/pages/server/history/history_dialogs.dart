// Confirmations of the history: restore, delete, restore an intact file.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';

/// «Not available now» notice when someone holds a live lock.
Widget? _lockedAlert(BuildContext context, SpaceSummary sp) {
  final l = sp.lock;
  if (l == null || l.stale) return null;
  final s = context.s.versions;
  return MsAlert(
    tone: MsTone.error,
    title: s.restoreBlockedTitle,
    text: s.restoreBlocked(l.name, sp.name),
  );
}

class RestoreDialog extends StatelessWidget {
  const RestoreDialog({required this.space, required this.gen, required this.next});

  final SpaceSummary space;
  final GenerationSummary gen;
  final int next;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final h = s.server.history;
    final g = gen;
    final blocked = _lockedAlert(context, space);
    return MsDialog(
      title: s.versions.restoreTitle(g.n),
      icon: MsIcons.history,
      onDismiss: () => Navigator.of(context).pop(false),
      body: MsStack(
        gap: 16,
        children: [
          MsText.rich([
            for (final p in s.versions.restoreBody(
              g,
              head: space.headN,
              when: s.fmt.when(app.localTime(g.ts), app.now()),
            ))
              MsSpan(p.$1, strong: p.$2),
          ]),
          MsFacts([MsFact(s.versions.nextPlayer, s.versions.startsFrom(next))]),
          ?blocked,
        ],
      ),
      actions: [
        MsButton(
          label: s.actions.cancel,
          variant: MsButtonVariant.text,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        MsButton(
          label: h.restore,
          variant: MsButtonVariant.primary,
          onPressed: blocked != null ? null : () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

class DeleteDialog extends StatefulWidget {
  const DeleteDialog({required this.space, required this.gen});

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
        MsButton(
          label: s.actions.cancel,
          variant: MsButtonVariant.text,
          onPressed: () => Navigator.of(context).pop(false),
        ),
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
  const RestoreFileDialog({required this.space, required this.report});

  final SpaceSummary space;
  final DamagedReport report;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final h = s.server.history;
    final f = s.fmt;
    final from = f.gen(report.lastIntact!);
    final blocked = _lockedAlert(context, space);
    return MsDialog(
      title: h.restoreFileTitle,
      icon: MsIcons.warn,
      onDismiss: () => Navigator.of(context).pop(false),
      body: MsStack(
        gap: 16,
        children: [
          MsText(report.file.path, role: MsTextRole.mono),
          MsText(h.restoreFileBody(from, f.gen(space.headN), f.gen(space.headN + 1))),
          ?blocked,
        ],
      ),
      actions: [
        MsButton(
          label: s.actions.cancel,
          variant: MsButtonVariant.text,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        MsButton(
          label: h.restoreFileConfirm,
          variant: MsButtonVariant.primary,
          onPressed: blocked != null ? null : () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}
