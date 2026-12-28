// Deleting the old versions, of one server or of all.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_l10n/ui.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'scope.dart';

/// What a cleanup of [space], or of every server, would delete.
({int versions, int bytes}) cleanupOutcome(GcPreview preview, SpaceSummary? space) {
  if (space == null) return (versions: preview.now - preview.after, bytes: preview.bytes);
  final row = preview.spaces.where((r) => r.id == space.id).firstOrNull;
  return row == null ? (versions: 0, bytes: 0) : (versions: row.now - row.after, bytes: row.bytes);
}

/// The one form of the cleanup, a row for an `MsList` or for a dialog: how many
/// versions to keep, what that deletes, and the button.
///
/// The page owns [controller], which starts at `CleanupKeep.preset`, and reads a
/// new [preview] at every [onKeep].
class CleanupForm extends StatelessWidget {
  const CleanupForm({
    super.key,
    this.space,
    required this.controller,
    required this.preview,
    required this.onKeep,
    this.onClean,
    this.onRetry,
    this.showButton = true,
    this.busy = false,
    this.error,
  });

  /// Null for every server.
  final SpaceSummary? space;
  final TextEditingController controller;

  /// For the number in the field; null while it is being counted.
  final GcPreview? preview;

  /// The number changed; null if it is not one the hub accepts.
  final ValueChanged<int?> onKeep;

  /// Asks with [confirmCleanup] and then cleans. The button works only with
  /// something to delete.
  final VoidCallback? onClean;

  /// Counts again, after an [error].
  final VoidCallback? onRetry;

  /// False in a dialog that has the button among its own.
  final bool showButton;

  /// The cleanup is running.
  final bool busy;

  /// Why the preview or the cleanup failed.
  final String? error;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final v = context.views;
      final s = v.strings;
      final c = s.cleanup;
      final keep = CleanupKeep.parse(controller.text);
      final p = preview;
      final ready = p != null && keep != null && (p.keep == null || p.keep == keep);
      final out = ready ? cleanupOutcome(p, space) : null;
      final removes = out?.versions ?? 0;
      final (said, bad) = keep == null
          ? (c.keepInvalid, true)
          : error != null
          ? (error!, true)
          : out == null
          ? (c.counting, false)
          : removes <= 0
          ? (c.nothing, false)
          : (c.wouldFree(removes, s.fmt.size(out.bytes)), false);
      final rows = !ready || space != null
          ? const <GcPreviewRow>[]
          : [
              for (final r in p.spaces)
                if (r.now != r.after || r.ownRules) r,
            ];
      return MsSettingRow(
        icon: MsIcons.trash,
        title: c.run,
        description: c.about,
        wideControl: true,
        control: MsWrap(
          gap: 12,
          children: [
            MsTextInput(
              controller: controller,
              semanticLabel: c.keepLabel,
              width: 88,
              unit: c.unit,
              failed: keep == null,
              enabled: !busy,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (t) => onKeep(CleanupKeep.parse(t)),
            ),
            if (showButton)
              MsButton(
                label: c.button(space?.name),
                loading: busy,
                onPressed: busy || removes <= 0 ? null : onClean,
              ),
          ],
        ),
        below: MsStack(
          gap: 12,
          children: [
            Semantics(
              liveRegion: true,
              child: MsText(said, tone: bad ? MsTextTone.error : MsTextTone.secondary),
            ),
            if (keep != null && error != null && onRetry != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: MsButton(
                  label: s.actions.retry,
                  icon: MsIcons.refresh,
                  onPressed: busy ? null : onRetry,
                ),
              ),
            if (rows.isNotEmpty)
              MsFacts([
                for (final r in rows)
                  MsFact(
                    r.name,
                    [
                      if (r.now == r.after)
                        s.versions.count(r.now)
                      else ...[
                        c.fromTo(r.now, r.after),
                        s.fmt.size(r.bytes),
                      ],
                      if (r.ownRules) c.ownRules,
                    ].join(', '),
                  ),
              ]),
          ],
        ),
      );
    },
  );
}

/// Asks before a cleanup that keeps the last [keep] versions of [space], or of
/// every server.
Future<bool> confirmCleanup(
  BuildContext context, {
  SpaceSummary? space,
  required int keep,
  required GcPreview preview,
}) {
  final s = context.views.strings;
  final out = cleanupOutcome(preview, space);
  return showMsConfirm(
    context: context,
    steps: [
      MsConfirmStep(
        icon: MsIcons.trash,
        title: s.cleanup.confirmTitle(space?.name),
        cancelLabel: s.actions.cancel,
        confirmLabel: s.cleanup.run,
        body: MsStack(
          children: [
            MsText(
              s.cleanup.confirmBody(
                space?.name,
                keep: keep,
                versions: out.versions,
                size: s.fmt.size(out.bytes),
              ),
            ),
            MsText(s.cleanup.forever, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
          ],
        ),
      ),
    ],
  );
}
