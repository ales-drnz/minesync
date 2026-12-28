// Parts shared by version rows (Overview, History).
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

/// Color of a version's number: green save, blue automatic, yellow restore (the
/// title says it in words).
MsTextTone genTone(GenerationKind kind) => switch (kind) {
  GenerationKind.push => MsTextTone.free,
  GenerationKind.autosave => MsTextTone.play,
  GenerationKind.restore => MsTextTone.stale,
};

/// Version number in a 72-wide column («#9999» fits): titles stay aligned even
/// with #10 and beyond.
class GenLevel extends StatelessWidget {
  const GenLevel({super.key, required this.text, required this.kind, this.semanticLabel});

  final String text;
  final GenerationKind kind;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: PixelScope.of(context).d(72),
    child: MsText(
      text,
      role: MsTextRole.titleS,
      tone: genTone(kind),
      maxLines: 1,
      semanticsLabel: semanticLabel,
    ),
  );
}
