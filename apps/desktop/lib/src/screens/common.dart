// Pieces shared by the screens: page frame, loading, text with bold parts.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';

/// Space around the content of a page: 32 dp, 24 in a narrow window, 16 in a
/// very narrow one.
double pagePadding(BuildContext context) =>
    PixelScope.of(context).d(MsTheme.phoneOf(context) ? 16 : (MsTheme.stackOf(context) ? 24 : 32));

/// Content of a screen: it scrolls, with the [pagePadding] around and up to
/// [MsWidths.page] wide. [gap] is between the sections, in dp.
class ScreenBody extends StatelessWidget {
  const ScreenBody({super.key, required this.children, this.gap = 24});

  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.all(pagePadding(context)),
    child: Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: PixelScope.of(context).d(MsWidths.page)),
        // before a bar at the foot, also what is out of sight
        child: FocusTraversalGroup(
          child: MsStack(gap: gap, children: children),
        ),
      ),
    ),
  );
}

/// [text] over blinking blocks, while what goes there is read.
class LoadingNote extends StatelessWidget {
  const LoadingNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => MsLoading(
    label: text,
    child: MsStack(
      gap: 8,
      children: [
        MsText(text, tone: MsTextTone.secondary),
        const MsSkeleton(height: 12),
      ],
    ),
  );
}

/// Text with bold parts.
class RichLine extends StatelessWidget {
  const RichLine(
    this.parts, {
    super.key,
    this.role = MsTextRole.body,
    this.tone = MsTextTone.primary,
  });

  final Rich parts;
  final MsTextRole role;
  final MsTextTone tone;

  @override
  Widget build(BuildContext context) => MsText.rich(
    [for (final (text, strong) in parts) MsSpan(text, strong: strong)],
    role: role,
    tone: tone,
  );
}

/// The `server-icon.png` of [sp] on the hub, for an `MsTile`; null while there is
/// no hub. The address changes with the version, so a new icon is read again.
ImageProvider? serverIcon(AppState app, SpaceSummary sp) {
  final base = app.client?.base;
  if (base == null) return null;
  final id = Uri.encodeComponent(sp.id);
  return NetworkImage('${base.resolve('api/v1/spaces/$id/icon?v=${sp.head?.n ?? 0}')}');
}
