// Bar of the unsaved changes.

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import 'admin_data.dart';

/// Bar with the changes not saved yet, of whichever section, below the rows:
/// «Cancel», «Save and apply».
class SaveBar extends StatelessWidget {
  const SaveBar({super.key});

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final a = context.s.admin;
    final n = d.pending + d.invalid;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: PixelScope.of(context).d(MsWidths.form)),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          label: a.unsavedRegion,
          child: MsChangeBar(
            count: n,
            title: a.unsaved(n),
            text: d.saving
                ? a.saving
                : d.failed
                ? a.saveFailed
                : d.invalid > 0
                ? a.toFix(d.invalid)
                : a.autosaveSoon,
            actions: [
              MsButton(
                label: a.discard,
                variant: MsButtonVariant.text,
                onPressed: d.saving ? null : d.discard,
              ),
              MsButton(
                label: a.saveNow,
                variant: MsButtonVariant.primary,
                icon: MsIcons.check,
                loading: d.saving,
                onPressed: d.saving || d.pending == 0 ? null : d.flush,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
