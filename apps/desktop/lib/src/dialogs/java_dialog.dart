// Java is missing: how to install it.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../screens/common.dart';
import '../state/app_state.dart';
import '../state/space_state.dart';

/// «text (note, note)»: the notes in parentheses, if any.
String _withNotes(String text, List<String> notes) =>
    notes.isEmpty ? text : '$text (${notes.join(', ')})';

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
          icon: MsIcons.java,
          onDismiss: () => Navigator.of(context).pop(),
          body: MsStack(
            children: [
              MsText(s.javaNeeds(state.requiredJava)),
              if (list == null)
                LoadingNote(s.javaSearching)
              else if (list.isEmpty)
                MsAlert(
                  title: s.javaNone,
                  text: state.requiredJava > 0 ? s.javaNoneText(state.requiredJava) : null,
                  tone: MsTone.stale,
                )
              else
                MsRadioGroup<String>(
                  semanticLabel: s.java,
                  value: chosen?.path ?? '',
                  options: [
                    for (final j in list)
                      MsRadioOption(
                        value: j.path,
                        label: s.javaOption(j.major),
                        description: _withNotes(app.displayPath(j.path), [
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
              variant: MsButtonVariant.text,
              icon: MsIcons.refresh,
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
