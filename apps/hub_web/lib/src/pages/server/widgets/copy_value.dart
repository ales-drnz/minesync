// A value with its «Copy» button.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../widgets/feedback.dart';

/// A value to copy: mono text and «Copy» button.
class CopyValue extends StatelessWidget {
  const CopyValue({
    super.key,
    required this.value,
    required this.copyLabel,
    this.role = MsTextRole.mono,
  });

  final String value;

  /// Name of the button («Copy fixed address»).
  final String copyLabel;
  final MsTextRole role;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: PixelScope.of(context).d(8),
    children: [
      Flexible(child: MsText(value, role: role)),
      MsButton.icon(
        icon: MsIcons.copy,
        label: copyLabel,
        onPressed: () => copyToClipboard(context, value),
      ),
    ],
  );
}
