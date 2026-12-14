// Parts shared by version rows (Overview, History): number in the type's color,
// in a fixed column, and author in their color followed by the other data. As
// in the app.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

/// Color of a version's number: green save, blue automatic, yellow restore (the
/// title says it in words).
MsLevelTone levelTone(GenerationKind kind) => switch (kind) {
  GenerationKind.push => MsLevelTone.accent,
  GenerationKind.autosave => MsLevelTone.info,
  GenerationKind.restore => MsLevelTone.warn,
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
    child: Align(
      alignment: Alignment.centerLeft,
      child: MsLevel(text, tone: levelTone(kind), semanticLabel: semanticLabel),
    ),
  );
}

/// Author in their color ([MsNameTag]) and the other data ([MsMeta]) in a row
/// that wraps.
class GenMeta extends StatelessWidget {
  const GenMeta({super.key, required this.author, required this.items});

  final String author;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return Wrap(
      spacing: g.d(4),
      runSpacing: g.d(4),
      children: [
        MsNameTag(author),
        for (final m in items) MsMeta([m]),
      ],
    );
  }
}
