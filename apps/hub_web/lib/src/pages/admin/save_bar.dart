// Bar of the unsaved changes.

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import 'admin_data.dart';

/// Bottom bar with the pending changes: «Cancel», «Save and apply».
class SaveBar extends StatelessWidget {
  const SaveBar();

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final a = context.s.admin;
    final g = PixelScope.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: g.d(MsSize.maxWidth - 48)),
      child: Semantics(
        container: true,
        label: a.unsavedRegion,
        child: MsPanel(
          raised: true,
          child: MsRow(
            gap: 16,
            children: [
              MsPill(d.pending == 0 ? a.saving : a.unsaved(d.pending), tone: MsStatusTone.warn),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: g.d(520)),
                child: MsText.small(a.autosaveSoon, tone: MsTextTone.secondary),
              ),
              MsButton(
                label: a.discard,
                variant: MsButtonVariant.ghost,
                onPressed: d.saving ? null : d.discard,
              ),
              MsButton(
                label: a.saveNow,
                variant: MsButtonVariant.primary,
                icon: const MsIcon(MsIcons.save),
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
