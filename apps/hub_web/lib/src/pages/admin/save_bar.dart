// Bar of the unsaved changes.

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import 'admin_data.dart';

/// Bottom bar with the pending changes: «Cancel», «Save and apply».
class SaveBar extends StatelessWidget {
  const SaveBar({super.key});

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final a = context.s.admin;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: a.unsavedRegion,
      child: MsChangeBar(
        count: d.pending,
        title: a.unsaved(d.pending),
        text: d.saving ? a.saving : a.autosaveSoon,
        actions: [
          MsButton(
            label: a.discard,
            variant: MsButtonVariant.text,
            onPressed: d.saving ? null : d.discard,
          ),
          MsButton(
            label: a.saveNow,
            variant: MsButtonVariant.primary,
            icon: MsIcons.save,
            loading: d.saving,
            onPressed: d.saving ? null : d.flush,
          ),
        ],
      ),
    );
  }
}
