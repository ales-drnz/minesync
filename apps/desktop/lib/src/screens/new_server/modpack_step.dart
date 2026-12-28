// Step: the modpack, from the catalogue or from a file.

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../pack_browser/pack_browser_view.dart';
import '../pack_browser/pack_summary.dart';
import 'wizard.dart';

class ModpackStep extends StatelessWidget {
  const ModpackStep({super.key, required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    final pb = context.s.packBrowser;
    if (c.imported == null) {
      return WizardPage(
        c: c,
        title: s.modpackTitle,
        text: c.packSource == NsPackSource.file ? pb.fileIntro : null,
        hasNext: false,
        children: [
          MsSegmented<NsPackSource>(
            semanticLabel: pb.sourceLabel,
            value: c.packSource,
            segments: [
              MsSegment(value: NsPackSource.browse, label: pb.sourceBrowse, icon: MsIcons.globe),
              MsSegment(value: NsPackSource.file, label: pb.sourceFile, icon: MsIcons.folder),
            ],
            onChanged: c.setPackSource,
          ),
          if (c.packSource == NsPackSource.browse) PackBrowserView(c: c) else _MrpackFile(c: c),
        ],
      );
    }
    final why = c.importing
        ? s.wait
        : c.nameError != null
        ? s.needName
        : javaMissing(context, c);
    final next = why == null ? c.next : null;
    final java = javaRow(context, c);
    return WizardPage(
      c: c,
      title: s.modpackTitle,
      next: next,
      why: why,
      children: [
        ServerNameField(c: c, onSubmitted: next),
        PackSummary(c: c),
        if (java != null) MsList(children: [java]),
      ],
    );
  }
}

/// «From a .mrpack file»: the path of the file on the PC.
class _MrpackFile extends StatefulWidget {
  const _MrpackFile({required this.c});
  final NewServerController c;

  @override
  State<_MrpackFile> createState() => _MrpackFileState();
}

class _MrpackFileState extends State<_MrpackFile> {
  late final _path = TextEditingController(text: widget.c.mrpackPath);

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    final c = widget.c;
    return MsTextInput(
      label: s.mrpackPath,
      help: s.mrpackHint,
      error: c.importError == null ? null : '${s.importError}: ${c.importError}',
      icon: MsIcons.folder,
      controller: _path,
      mono: true,
      autofocus: true,
      onChanged: (v) => c.mrpackPath = v,
      onSubmitted: (_) => c.openMrpack(),
      actions: [
        MsButton(
          label: s.open,
          variant: MsButtonVariant.primary,
          size: MsButtonSize.medium,
          loading: c.importing,
          onPressed: c.importing ? null : c.openMrpack,
        ),
      ],
    );
  }
}
