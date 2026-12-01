// Pezzi comuni alle righe di una versione (Panoramica, Storia): numero nel
// colore del tipo, in una colonna fissa, e autore nel suo colore seguito
// dagli altri dati. Come nell'app.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

/// Colore del numero di una versione: verde salvataggio, blu automatico,
/// giallo ripristino (il titolo lo dice a parole).
MsLevelTone levelTone(GenerationKind kind) => switch (kind) {
  GenerationKind.push => MsLevelTone.accent,
  GenerationKind.autosave => MsLevelTone.info,
  GenerationKind.restore => MsLevelTone.warn,
};

/// Numero di una versione in una colonna larga 72 (ci sta «#9999»): i titoli restano
/// allineati anche con #10 e oltre.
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

/// Autore nel suo colore ([MsNameTag]) e gli altri dati ([MsMeta]) in una
/// fila che va a capo.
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
