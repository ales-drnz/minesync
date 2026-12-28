// Java is missing: how to install it.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';
import '../state/space_state.dart';
import 'dialog_text.dart';

/// Choice of the Java to use for a server.
Future<void> showJavaDialog(BuildContext context, SpaceState ss) {
  unawaited(ss.ensureJava());
  return showMsDialog<void>(
    context: context,
    builder: (_) => JavaDialog(state: ss),
  );
}

class JavaDialog extends StatelessWidget {
  const JavaDialog({super.key, required this.state});

  final SpaceState state;

  @override
  Widget build(BuildContext context) {
    final s = context.s.server;
    final app = AppStateScope.of(context);
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final list = state.javas;
        final chosen = state.java;
        final best = list == null ? null : pickJava(list, state.requiredJava);
        return MsDialog(
          title: s.javaTitle(app.space(state.id)?.name ?? state.id),
          icon: const MsIcon(MsIcons.java),
          onDismiss: () => Navigator.of(context).pop(),
          body: MsStack(
            children: [
              MsText(s.javaNeeds(state.requiredJava)),
              if (list == null)
                MsRow(children: [const MsSpinner(), MsText.small(s.javaSearching)])
              else if (list.isEmpty)
                MsAlert(
                  title: s.javaNone,
                  text: state.requiredJava > 0 ? s.javaNoneText(state.requiredJava) : null,
                  tone: MsAlertTone.warn,
                )
              else
                MsRadioGroup<String>(
                  semanticLabel: s.java,
                  value: chosen?.path ?? '',
                  options: [
                    for (final j in list)
                      MsRadioOption(
                        value: j.path,
                        title: s.javaOption(j.major),
                        description: withNotes(app.displayPath(j.path), [
                          if (j.insideServer) s.javaInPack,
                          if (identical(j, best)) s.javaRecommended,
                        ]),
                      ),
                  ],
                  onChanged: (path) {
                    final j = list.firstWhere((j) => j.path == path);
                    state.useJava(j);
                  },
                ),
            ],
          ),
          actions: [
            MsButton(
              label: s.javaRescan,
              variant: MsButtonVariant.ghost,
              icon: const MsIcon(MsIcons.refresh),
              onPressed: state.javaLoading ? null : () => state.ensureJava(force: true),
            ),
            MsButton(
              label: context.s.actions.close,
              variant: MsButtonVariant.primary,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        );
      },
    );
  }
}
