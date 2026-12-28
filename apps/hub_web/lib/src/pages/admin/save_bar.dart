// Bar of the unsaved changes.

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import 'admin_data.dart';

/// Bottom bar with the changes not saved yet, of whichever section, below the
/// rows: «Cancel», «Save and apply».
class SaveBar extends StatelessWidget {
  const SaveBar({super.key});

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final a = context.s.admin;
    final g = PixelScope.of(context);
    final phone = MsTheme.phoneOf(context);
    final n = d.pending + d.invalid;
    // the column of the sections and its gap, as in MsSectionedPage
    final left = phone ? 16.0 : 32.0 + (MsTheme.stackOf(context) ? 208 + 24 : 240 + 32);
    return Padding(
      padding: EdgeInsets.fromLTRB(g.d(left), g.d(8), g.d(phone ? 16 : 32), g.d(16)),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: g.d(MsWidths.form)),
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
                  ? a.toFix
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
      ),
    );
  }
}
