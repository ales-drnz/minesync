// Names and values, a row each.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

/// The rows of [facts]; the value is under its name where the text is large, and
/// on a phone when it has a button.
class FactRows extends StatelessWidget {
  const FactRows(this.facts, {super.key});

  final List<MsFact> facts;

  @override
  Widget build(BuildContext context) {
    final d = PixelScope.of(context).d;
    final phone = MsTheme.phoneOf(context);
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.4;
    return MsList(
      dense: true,
      children: [
        for (final f in facts)
          MsRowBox(
            controls: f.child != null,
            child: Builder(
              builder: (context) {
                final term = MsText(f.term, tone: MsTextTone.secondary);
                final value =
                    f.child ?? MsText(f.value!, role: f.mono ? MsTextRole.mono : MsTextRole.label);
                return large || (phone && f.child != null)
                    ? MsStack(gap: 4, children: [term, value])
                    : Row(
                        spacing: d(16),
                        children: [
                          SizedBox(width: d(144), child: term),
                          Expanded(child: value),
                        ],
                      );
              },
            ),
          ),
      ],
    );
  }
}
