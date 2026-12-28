// Step: the modpack, from the catalogue or from a file.

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../pack_browser/pack_browser_view.dart';
import '../pack_browser/pack_summary.dart';
import 'wizard.dart';

class ModpackStep extends StatelessWidget {
  const ModpackStep({required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    final pb = context.s.packBrowser;
    final imp = c.imported;
    final why = imp == null || c.importing
        ? (c.importing ? s.wait : s.needPack)
        : c.nameError != null
        ? s.needName
        : javaMissing(context, c);
    final next = why == null ? c.next : null;
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(s.modpackTitle),
        MsStack(
          children: [
            if (imp == null) ...[
              MsSegmented<NsPackSource>(
                semanticLabel: pb.sourceLabel,
                value: c.packSource,
                segments: [
                  MsSegment(
                    value: NsPackSource.browse,
                    label: pb.sourceBrowse,
                    icon: MsIcons.globe,
                  ),
                  MsSegment(value: NsPackSource.file, label: pb.sourceFile, icon: MsIcons.folder),
                ],
                onChanged: c.setPackSource,
              ),
              if (c.packSource == NsPackSource.browse) PackBrowserView(c: c) else _MrpackFile(c: c),
            ] else ...[
              ServerNameField(c: c, onSubmitted: next),
              PackSummary(c: c),
              javaAlert(context, c),
            ],
          ],
        ),
        MsWrap(
          end: true,
          children: [WizardNav(c: c, next: next, why: why)],
        ),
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
    return MsStack(
      children: [
        MsText(context.s.packBrowser.fileIntro, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
        MsTextInput(
          label: s.mrpackPath,
          help: s.mrpackHint,
          error: c.importError == null ? null : '${s.importError}: ${c.importError}',

          controller: _path,
          mono: true,
          autofocus: true,
          onChanged: (v) => c.mrpackPath = v,
          onSubmitted: (_) => c.openMrpack(),
          actions: [
            MsButton(
              label: s.open,
              loading: c.importing,
              onPressed: c.importing ? null : c.openMrpack,
            ),
          ],
        ),
      ],
    );
  }
}
