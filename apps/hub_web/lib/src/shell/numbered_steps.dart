// What to do, in order: access denied, first steps of the download.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

/// Rows with a number, a title and a text.
class NumberedSteps extends StatelessWidget {
  const NumberedSteps(this.steps, {super.key});
  final List<(String, String)> steps;

  @override
  Widget build(BuildContext context) => MsList(
    children: [
      for (final (i, (title, text)) in steps.indexed)
        MsListRow(
          leading: MsText('${i + 1}', role: MsTextRole.titleM),
          title: title,
          meta: [text],
        ),
    ],
  );
}
