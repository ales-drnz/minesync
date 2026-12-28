// Local changes that never reached the hub: what to keep.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';

/// Conflict data shown in the dialog.
@immutable
final class ConflictFacts {
  const ConflictFacts({
    required this.server,
    required this.changed,
    required this.removed,
    this.lastAuthor,
  });

  factory ConflictFacts.of(SessionController s, {String? lastAuthor}) => ConflictFacts(
    server: s.name,
    changed: s.conflict?.changed.length ?? 0,
    removed: s.conflict?.removed.length ?? 0,
    lastAuthor: lastAuthor,
  );

  final String server;
  final int changed;
  final int removed;

  /// Who uploaded the hub's latest version (and when), if known.
  final String? lastAuthor;
}

/// Local changes that never reached the hub, with the hub having moved on:
/// three choices. «Upload local changes as a new version…» asks for a second confirmation.
class ConflictDialog extends StatefulWidget {
  const ConflictDialog({super.key, required this.facts, required this.onChoice});

  final ConflictFacts facts;
  final ValueChanged<ConflictChoice> onChoice;

  @override
  State<ConflictDialog> createState() => _ConflictDialogState();
}

class _ConflictDialogState extends State<ConflictDialog> {
  bool _second = false;

  @override
  Widget build(BuildContext context) {
    final t = context.s.sessionDialogs;
    final f = widget.facts;
    if (_second) {
      return MsDialog(
        key: const ValueKey('conflict2'),
        title: t.conflict2Title,
        step: t.conflict2Step,
        tone: MsDialogTone.danger,
        icon: MsIcons.upload,
        onDismiss: () => setState(() => _second = false),
        body: MsStack(
          gap: 12,
          children: [
            MsText(t.conflict2Text),
            MsFacts([
              MsFact(t.uploading, t.uploadingValue(f.changed, f.removed)),
              MsFact(t.replaced, t.replacedValue(f.lastAuthor)),
              MsFact(t.goBack, t.goBackValue),
            ]),
            MsText(t.conflict2Hint, tone: MsTextTone.secondary, role: MsTextRole.bodyS),
          ],
        ),
        actions: [
          MsButton(
            label: t.noGoBack,
            autofocus: true,
            onPressed: () => setState(() => _second = false),
          ),
          MsButton(
            label: t.confirmKeepMine,
            variant: MsButtonVariant.danger,
            onPressed: () => widget.onChoice(ConflictChoice.keepMine),
          ),
        ],
      );
    }
    return MsDialog(
      key: const ValueKey('conflict1'),
      title: t.conflictTitle,
      tone: MsDialogTone.warn,
      icon: MsIcons.warn,
      onDismiss: () => widget.onChoice(ConflictChoice.cancel),
      // two choices of the same weight: neither is the one to press by habit
      body: MsStack(
        children: [
          MsText(t.conflictText(f.server)),
          MsFacts([MsFact(t.changedFiles, '${f.changed}'), MsFact(t.removedFiles, '${f.removed}')]),
          MsList(
            semanticLabel: t.conflictTitle,
            children: [
              MsListRow(
                leading: const MsIcon(MsIcons.download),
                title: t.useHub,
                onPressed: () => widget.onChoice(ConflictChoice.useHub),
              ),
              MsListRow(
                leading: const MsIcon(MsIcons.upload),
                title: t.keepMine,
                onPressed: () => setState(() => _second = true),
              ),
            ],
          ),
        ],
      ),
      actions: [
        MsButton(
          label: context.s.actions.cancel,
          autofocus: true,
          onPressed: () => widget.onChoice(ConflictChoice.cancel),
        ),
      ],
    );
  }
}

/// Shows the conflict dialog; Esc or «Cancel» give [ConflictChoice.cancel].
Future<ConflictChoice> showConflictDialog(BuildContext context, ConflictFacts facts) async {
  final r = await showMsDialog<ConflictChoice>(
    context: context,
    builder: (ctx) => ConflictDialog(facts: facts, onChoice: (c) => Navigator.of(ctx).pop(c)),
  );
  return r ?? ConflictChoice.cancel;
}
