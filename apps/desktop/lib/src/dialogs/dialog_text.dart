// Small texts shared by the dialogs.

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

/// «text (note, note)»: the notes in parentheses, if any.
String withNotes(String text, List<String> notes) =>
    notes.isEmpty ? text : '$text (${notes.join(', ')})';

/// [MsFacts] entry with several short values as labels.
MsFact metaFact(String term, List<String> items) =>
    MsFact(term, items.join(', '), child: MsMeta(items));

/// Body paragraph of a dialog.
Widget dialogText(String text, {MsTextTone tone = MsTextTone.primary, bool small = false}) =>
    small ? MsText.small(text, tone: tone) : MsText(text, tone: tone);
