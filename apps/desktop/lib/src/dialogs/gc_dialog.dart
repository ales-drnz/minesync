// Manual cleanup of the hub disk.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../screens/common.dart';
import '../screens/errors.dart';
import '../state/app_state.dart';
import 'dialog_text.dart';

/// Choices of the dialog (versions to keep per server).
const gcKeepChoices = [5, 10, 20, 50];

/// «Clean up…» (admin): preview of what is removed, confirmation, cleanup
/// and notification with the result.
Future<void> showGcDialog(BuildContext context) async {
  final app = AppStateScope.read(context);
  final s = context.s;
  final r = await showMsDialog<GcReport>(
    context: context,
    builder: (_) => GcDialog(preview: app.gcPreview, run: app.runGc),
  );
  if (r != null && context.mounted) {
    toast(context, s.cleanup.done(r.generations, s.fmt.size(r.bytes)));
  }
}

class GcDialog extends StatefulWidget {
  const GcDialog({super.key, required this.preview, required this.run});

  final Future<GcPreview> Function(int keep) preview;
  final Future<GcReport> Function(int keep) run;

  @override
  State<GcDialog> createState() => _GcDialogState();
}

class _GcDialogState extends State<GcDialog> {
  var _keep = CleanupKeep.preset;
  GcPreview? _preview;
  Object? _error;
  var _running = false;

  /// Latest request: an old response does not overwrite the new one.
  var _ask = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final ask = ++_ask;
    setState(() {
      _preview = null;
      _error = null;
    });
    try {
      final p = await widget.preview(_keep);
      if (mounted && ask == _ask) setState(() => _preview = p);
    } on Object catch (e) {
      if (mounted && ask == _ask) setState(() => _error = e);
    }
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final r = await widget.run(_keep);
      if (mounted) Navigator.of(context).pop(r);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _running = false;
          _error = e;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    final s = strings.home;
    final f = strings.fmt;
    final p = _preview;
    final nothing = p != null && p.now == p.after;
    return MsDialog(
      title: s.gcTitle,
      icon: const MsIcon(MsIcons.trash),
      onDismiss: _running ? null : () => Navigator.of(context).pop(),
      body: MsStack(
        children: [
          MsText(s.gcText, tone: MsTextTone.secondary),
          MsField(
            label: strings.cleanup.keepLabel,
            child: MsSegmented<int>(
              semanticLabel: strings.cleanup.keepLabel,
              value: _keep,
              segments: [for (final n in gcKeepChoices) MsSegment(value: n, label: s.gcKeepN(n))],
              onChanged: _running
                  ? null
                  : (n) {
                      setState(() => _keep = n);
                      unawaited(_load());
                    },
            ),
          ),
          if (p == null && _error == null)
            MsRow(
              gap: 8,
              children: [
                const MsSpinner(),
                MsText.small(s.gcLoading, tone: MsTextTone.secondary),
              ],
            ),
          if (p != null) ...[
            MsFacts([
              MsFact(s.gcVersions, s.gcVersionsValue(p.now, p.after)),
              MsFact(strings.cleanup.freed, f.size(p.bytes)),
              for (final r in p.spaces.where((r) => r.now != r.after || r.ownRules))
                metaFact(r.name, [
                  s.gcVersionsValue(r.now, r.after),
                  f.size(r.bytes),
                  if (r.ownRules) strings.cleanup.ownRules,
                ]),
            ]),
            MsText.small(
              nothing ? strings.cleanup.nothing : strings.cleanup.forever,
              tone: MsTextTone.secondary,
            ),
          ],
          if (_error != null)
            MsAlert(
              tone: MsAlertTone.err,
              icon: const MsIcon(MsIcons.warn),
              title: strings.cleanup.failed,
              text: errorText(strings, _error!),
            ),
        ],
      ),
      actions: [
        MsButton(
          label: strings.actions.cancel,
          onPressed: _running ? null : () => Navigator.of(context).pop(),
        ),
        MsButton(
          label: strings.cleanup.run,
          variant: MsButtonVariant.danger,
          icon: const MsIcon(MsIcons.trash),
          loading: _running,
          onPressed: p == null || nothing || _running ? null : _run,
        ),
      ],
    );
  }
}
